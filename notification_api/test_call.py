"""Signaling unit/integration contract: no real users or notifications."""
import unittest
from unittest.mock import patch
from flask import Flask, g
from routes import call_api as api

class CallTest(unittest.TestCase):
    def setUp(self):
        self.app=Flask(__name__)
        api._rooms.clear()
        self.rows=[{"id":i,"name":f"Test {i}","photo_url":None} for i in range(1,6)]
        self.rowp=patch.object(api,"query_all",return_value=self.rows)
        self.chatp=patch.object(api,"query_one",return_value={"type":"group","title":"QA"})
        self.pushp=patch.object(api,"push_to_users",return_value={})
        self.rowp.start(); self.chatp.start(); self.push=self.pushp.start()
        self.addCleanup(self.rowp.stop); self.addCleanup(self.chatp.stop); self.addCleanup(self.pushp.stop)
        self.addCleanup(api._rooms.clear)

    def invoke(self, uid, fn, *args, data=None, method="GET", status=200, query=""):
        with self.app.test_request_context("/?"+query,method=method,json=data):
            g.user={"id":uid} if uid else None
            response, code=fn.__wrapped__(*args)
            self.assertEqual(code,status,response.json)
            return response.json.get("data")

    def test_group_mesh_signaling_cap_and_access(self):
        room=self.invoke(1,api.start_call,22,data={"video":True},method="POST",status=201)
        rid=room["id"]
        self.assertEqual(self.push.call_args.args[0],[2,3,4,5])
        self.assertEqual(self.invoke(2,api.incoming)["id"],rid)
        self.assertIsNone(self.invoke(6,api.incoming))
        self.invoke(6,api.poll_call,rid,status=404)
        for i in (2,3,4):
            self.invoke(i,api.join_call,rid,method="POST")
        self.invoke(5,api.join_call,rid,method="POST",status=409)
        peers=self.invoke(1,api.poll_call,rid)["peers"]
        self.assertEqual(len(peers),4)
        target=next(p for p in peers if p["id"]==2)
        offer={"to_id":2,"to_join":target["join_id"],"type":"offer","data":{"type":"offer","sdp":"v=0"}}
        self.invoke(1,api.send_signal,rid,data=offer,method="POST")
        self.assertEqual(len(self.invoke(2,api.poll_call,rid)["signals"]),1)
        self.assertFalse(self.invoke(3,api.poll_call,rid)["signals"])
        self.assertFalse(self.invoke(2,api.poll_call,rid,query="after=1")["signals"])
        self.invoke(6,api.send_signal,rid,data=offer,method="POST",status=404)
        self.invoke(2,api.leave_call,rid,method="POST")
        self.invoke(1,api.send_signal,rid,data=offer,method="POST",status=404)
        self.invoke(2,api.join_call,rid,method="POST")
        self.invoke(1,api.send_signal,rid,data=offer,method="POST",status=409)
        self.assertFalse(self.invoke(2,api.poll_call,rid)["signals"])
        self.invoke(1,api.leave_call,rid,method="POST")
        self.assertEqual(self.invoke(3,api.poll_call,rid)["state"],"active")
        for i in (2,3,4): self.invoke(i,api.leave_call,rid,method="POST")
        self.assertEqual(self.invoke(3,api.poll_call,rid)["state"],"ended")

    def test_private_decline_and_expiry(self):
        api.query_all.return_value=self.rows[:2]
        api.query_one.return_value={"type":"private","title":None}
        room=self.invoke(1,api.start_call,7,data={"video":False},method="POST",status=201)
        rid=room["id"]
        self.assertEqual(room["title"],"Test 2")
        self.invoke(2,api.leave_call,rid,method="POST")
        self.assertEqual(self.invoke(1,api.poll_call,rid)["state"],"ended")
        self.assertFalse(api._rooms[rid]["signals"])
        api._rooms.clear()
        with patch.object(api,"now",return_value=100):
            room=self.invoke(1,api.start_call,7,data={"video":True},method="POST",status=201)
        with patch.object(api,"now",return_value=170):
            self.assertEqual(self.invoke(1,api.poll_call,room["id"])["state"],"ended")

    def test_auth_scope_and_payload(self):
        self.invoke(None,api.start_call,1,method="POST",status=401)
        self.invoke(1,api.start_call,1,data={"video":"true"},method="POST",status=422)
        api.query_one.return_value=None
        self.invoke(1,api.start_call,1,data={"video":True},method="POST",status=404)

if __name__=="__main__":
    unittest.main()
