import http.client
import json
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path

from lift_server import connect, make_handler

SECRET = "s" * 32
WORKOUT = {
    "id": "A", "title": "Upper", "startedAt": 787917600, "endedAt": 787921200,
    "exercises": [{"name": "Press", "sets": [{"reps": 7, "weightKg": 20, "counted": 8, "confirmed": True, "ranges": [{"out": 50, "back": 51}]},
                                             {"reps": 8, "type": "warmup"}]}]}
RECORDING = '# {"schema":1,"id":"B","name":"Press","reps":8,"placement":"wrist","startedAt":"2026-12-20T18:05:01Z"}\n' \
            "t,ax\n0.0,0.1\n35.16,0.2\n"


class ServerTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = str(Path(folder.name) / "lift.db")
        server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.path, SECRET))
        self.port = server.server_port
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def put(self, name, body, secret=SECRET):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("PUT", f"/{secret}/{name}", body.encode())
        status = connection.getresponse().status
        connection.close()
        return status

    def query(self, sql):
        db = connect(self.path)
        try:
            return db.execute(sql).fetchall()
        finally:
            db.close()

    def test_keeps_workouts_and_recordings(self):
        self.assertEqual(self.put("A.json", json.dumps(WORKOUT)), 204)
        self.assertEqual(self.put("press_8reps.csv", RECORDING), 204)
        self.assertEqual(self.put("payload.json", '{"plans": [], "parameters": []}'), 204)
        self.assertEqual(self.query("SELECT title, started_at FROM workouts"), [("Upper", "2025-12-20 10:00:00")])
        self.assertEqual(self.query("SELECT exercise, number, type, weight_kg, reps, counted, confirmed FROM sets ORDER BY number"),
                         [("Press", 1, "normal", 20, 7, 8, 1), ("Press", 2, "warmup", None, 8, None, 0)])
        self.assertEqual(self.query("SELECT exercise, reps, reps_confirmed, started_at, seconds FROM recordings"),
                         [("Press", 8, 0, "2026-12-20 18:05:01", 35.2)])
        self.assertEqual(self.query("SELECT body FROM files WHERE name = 'press_8reps.csv'"), [(RECORDING.encode(),)])

    def test_sending_again_replaces(self):
        self.put("A.json", json.dumps(WORKOUT))
        self.put("A.json", json.dumps(WORKOUT | {"title": "Changed"}))
        self.assertEqual(self.query("SELECT title FROM workouts"), [("Changed",)])

    def test_refuses_what_is_not_from_the_app(self):
        self.assertEqual(self.put("A.json", "{}", secret="wrong"), 404)
        self.assertEqual(self.put("A.json", "not json"), 422)
        self.assertEqual(self.put("A.json", "[]"), 422)
        self.assertEqual(self.put("a.csv", "t,ax\n0,1\n"), 422)
        self.assertEqual(self.put("../A.json", "{}"), 400)
        self.assertEqual(self.put("A.exe", "{}"), 400)
        self.assertEqual(self.query("SELECT count(*) FROM sqlite_master WHERE name = 'files'")[0][0], 1)
        self.assertEqual(self.query("SELECT count(*) FROM files"), [(0,)])


if __name__ == "__main__":
    unittest.main()
