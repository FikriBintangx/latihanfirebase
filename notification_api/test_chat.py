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
