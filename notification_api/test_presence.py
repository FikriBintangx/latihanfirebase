"""Presence lease tests; synthetic user IDs, no active user data."""
import unittest
from unittest.mock import patch
from flask import Flask, g
import presence
from routes import mobile_api

class PresenceTest(unittest.TestCase):
    def setUp(self):
        presence._leases.clear(); presence._last_seen.clear()
        self.addCleanup(presence._leases.clear); self.addCleanup(presence._last_seen.clear)

    def test_online_offline_multi_device_and_expiration(self):
        with patch.object(presence.time,"monotonic",return_value=100):
            self.assertFalse(presence.snapshot(1)["is_online"])
            presence.touch(1,"device-a",True)
            presence.touch(1,"device-b",True)
            self.assertTrue(presence.snapshot(1)["is_online"])
            self.assertIsNotNone(presence.snapshot(1)["last_seen_at"])
            presence.touch(1,"device-a",False)
            self.assertTrue(presence.snapshot(1)["is_online"])
            presence.touch(1,"device-b",False)
            self.assertFalse(presence.snapshot(1)["is_online"])
            presence.touch(1,"device-a",True)
        with patch.object(presence.time,"monotonic",return_value=134):
            self.assertTrue(presence.snapshot(1)["is_online"])
        with patch.object(presence.time,"monotonic",return_value=136):
            self.assertFalse(presence.snapshot(1)["is_online"])
            self.assertIsNotNone(presence.snapshot(1)["last_seen_at"])

    def test_legacy_and_modern_separation(self):
        with patch.object(presence.time,"monotonic",return_value=10):
            presence.legacy_touch(2,{"X-Presence-Session":"modern"})
            self.assertFalse(presence.snapshot(2)["is_online"])
            presence.legacy_touch(2,{})
            self.assertTrue(presence.snapshot(2)["is_online"])
        with patch.object(presence.time,"monotonic",return_value=25):
            self.assertFalse(presence.snapshot(2)["is_online"])

    def test_endpoint_own_user_and_validation(self):
        app=Flask(__name__)
        with app.test_request_context("/",method="POST",json={"session":"a"*32,"active":True,"user_id":99}):
            g.user={"id":3}
            response,code=mobile_api.update_presence.__wrapped__()
            self.assertEqual(code,200)
            self.assertTrue(response.json["data"]["is_online"])
            self.assertFalse(presence.snapshot(99)["is_online"])
        with app.test_request_context("/",method="POST",json={"session":"a"*32,"active":"true"}):
            g.user={"id":3}
            self.assertEqual(mobile_api.update_presence.__wrapped__()[1],422)
        with app.test_request_context("/",method="POST",json={"session":"a"*32,"active":False}):
            g.user={"id":3}
            self.assertEqual(mobile_api.update_presence.__wrapped__()[1],200)
            self.assertFalse(presence.snapshot(3)["is_online"])
