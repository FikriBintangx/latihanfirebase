"""Integration test against a disposable MySQL socket with all three schemas."""
import os
import unittest
from unittest.mock import patch

import pymysql
from flask import Flask, g
from routes import chat_api as api
from db import execute


@unittest.skipUnless(os.getenv("CHAT_TEST_SOCKET"), "Requires disposable MySQL")
class ChatTest(unittest.TestCase):
    def test_conversation(self):
        app = Flask(__name__)
        with app.test_request_context(), patch.object(api, "push_to_users", return_value={}):
            g.db = pymysql.connect(unix_socket=os.environ["CHAT_TEST_SOCKET"], user="root",
                                   database="kampus_notif", cursorclass=pymysql.cursors.DictCursor)
            self.addCleanup(g.db.close)
            a, b, outsider = [execute("INSERT INTO users(firebase_uid,email) VALUES (%s,%s)", (i,i))
                              for i in ("a","b","c")]
            cid = execute("INSERT INTO conversations(created_by) VALUES (%s)", (a,))
            for uid in (a,b):
                execute("INSERT INTO conversation_members(conversation_id,user_id) VALUES (%s,%s)", (cid,uid))

            def call(uid, view, data=None, mid=None, method="POST", query="", status=200):
                g.user = {"id": uid}
                with app.test_request_context("/?" + query, method=method, json=data):
                    result = view.__wrapped__(cid, mid) if mid else view.__wrapped__(cid)
                    if not isinstance(result, tuple):
                        return result.data
                    self.assertEqual(result[1], status, result[0].json)
                    return result[0].json

            first = call(a, api.send_message, {"body":"halo"}, status=201)["data"]["id"]
            call(a, api.typing, {"active":True})
            page = call(b, api.get_messages)
            self.assertTrue(page["typing"])
            call(b, api.change_message, {"body":"no"}, first, status=403)
            call(b, api.change_message, None, first, "DELETE", status=403)
            call(a, api.change_message, {"body":"baru"}, first)
            r = call(b, api.change_message, {"reaction":"❤️"}, first)
            self.assertEqual(r["data"]["my_reaction"], "❤️")
            second = call(b, api.send_message, {"reply_id":first, "filename":"a.pdf","content":"YWJj"},status=201)["data"]
            self.assertEqual(second["quote"],"baru")
            self.assertEqual(call(a, api.download, mid=second["id"]), b"abc")
            call(outsider, api.download, mid=second["id"], status=404)
            self.assertEqual(len(call(a,api.get_messages,query="search=baru")["data"]),1)
            sync = call(a,api.get_messages,query=f"after_id={first}&since={page['cursor_time']}")
            self.assertTrue(sync["changes"][0]["edited"])
            call(a,api.change_message,None,first,"DELETE")
            self.assertEqual(call(b,api.get_messages)["data"][1]["quote"],"Pesan dihapus")
            call(b,api.change_message,None,second["id"],"DELETE")
            call(a,api.download,mid=second["id"],status=404)


    def test_group(self):
        app = Flask(__name__)
        with app.test_request_context(), patch.object(api, "push_to_users", return_value={}) as push:
            g.db = pymysql.connect(unix_socket=os.environ["CHAT_TEST_SOCKET"], user="root",
                                   database="kampus_notif", cursorclass=pymysql.cursors.DictCursor)
            self.addCleanup(g.db.close)
            ids = [execute("INSERT INTO users(firebase_uid,email,name,photo_url) VALUES (%s,%s,%s,%s)",
                           (n, n, n, "https://example.test/avatar.png")) for n in ("ga", "gb", "gc", "gd")]
            a,b,c,outsider = ids
            g.db.commit()

            def call(uid, view, *args, data=None, method="POST", status=200):
                g.user = {"id": uid}
                with app.test_request_context("/", method=method, json=data):
                    result = view.__wrapped__(*args)
                    self.assertEqual(result[1], status, result[0].json)
                    return result[0].json

            for bad in ([b], [b,b], [a,b], [b,True], [b,999999]):
                call(a, api.create_group, data={"title":"Kelas","user_ids":bad},
                     status=404 if bad[-1] == 999999 else 422)
            group = call(a, api.create_group, data={"title":"Kelas","user_ids":[b,c]}, status=201)["data"]
            cid = group["id"]
            self.assertEqual(group["member_count"],3)
            self.assertEqual(group["type"],"group")
            self.assertEqual(call(b,api.list_chats,method="GET")["data"][0]["id"],cid)
            self.assertFalse(call(outsider,api.list_chats,method="GET")["data"])
            self.assertEqual(len(call(a,api.chat_members,cid,method="GET")["data"]),3)
            call(outsider,api.chat_members,cid,method="GET",status=404)
            call(outsider,api.get_messages,cid,method="GET",status=404)
            call(outsider,api.send_message,cid,data={"body":"no"},status=404)
            first = call(a,api.send_message,cid,data={"body":"halo"},status=201)["data"]
            self.assertEqual(first["sender_photo_url"],"https://example.test/avatar.png")
            self.assertEqual(set(push.call_args.args[0]),{b,c})
            self.assertEqual(push.call_args.kwargs["data"]["chat_type"],"group")
            self.assertEqual(call(b,api.get_messages,cid,method="GET")["data"][0]["body"],"halo")
            call(b,api.mark_chat_read,cid,data={"last_message_id":first["id"]},method="PATCH")
            self.assertEqual(call(a,api.get_messages,cid,method="GET")["read_up_to"],0)
            call(c,api.mark_chat_read,cid,data={"last_message_id":first["id"]},method="PATCH")
            self.assertEqual(call(a,api.get_messages,cid,method="GET")["read_up_to"],first["id"])
            call(c,api.change_message,cid,first["id"],data={"reaction":"👍"},method="PATCH")
            call(outsider,api.change_message,cid,first["id"],data={"reaction":"👍"},method="PATCH",status=404)
            g.db.rollback()
