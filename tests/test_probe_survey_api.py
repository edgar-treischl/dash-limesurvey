import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "probe-survey-api.sh"


class ProbeTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.output = Path(self.directory.name) / "survey.json"
        self.calls = []
        self.mode = "success"
        test = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                test.calls.append(request)
                method = request["method"]
                if method == "get_session_key" and test.mode == "disabled":
                    self.send_response(200)
                    self.end_headers()
                    return
                if method == "get_session_key" and test.mode == "http_error":
                    self.send_response(503)
                    self.end_headers()
                    return
                group = {
                    "gid": "10", "group_name": "Feedback", "group_order": "0",
                    "description": "", "grelevance": "1",
                }
                question = {
                    "qid": "20", "gid": "10", "parent_qid": "0", "title": "CHOICE",
                    "question": "Choose one", "type": "L", "mandatory": "Y",
                    "question_order": "0", "relevance": "1", "help": "",
                    "answeroptions": {"A": {"answer": "First", "order": "0"}},
                    "subquestions": "No available answers",
                    "attributes": {"random_order": "0"}, "defaultvalue": None,
                }
                results = {
                    "get_session_key": "test-session",
                    "release_session_key": "OK",
                    "get_survey_properties": {
                        "sid": 447774, "language": "en", "active": "Y",
                        "additional_languages": "de", "format": "G", "anonymized": "Y",
                    },
                    "get_language_properties": {
                        "surveyls_title": "Feedback", "surveyls_description": "",
                        "surveyls_welcometext": "Welcome", "surveyls_endtext": "Thanks",
                    },
                    "list_groups": [{"gid": "10"}],
                    "list_questions": [{"qid": "20"}],
                    "get_group_properties": group,
                    "get_question_properties": question,
                    "get_fieldmap": {"447774X10X20": {"qid": "20", "type": "L"}},
                }
                if test.mode == "missing":
                    del question["relevance"]
                if test.mode == "missing_locale":
                    del results["get_language_properties"]["surveyls_title"]
                if test.mode == "rpc_error" and method == "list_questions":
                    results[method] = {"status": "No permission"}
                if test.mode == "release_error" and method == "release_session_key":
                    results[method] = {"status": "Invalid session key"}
                if test.mode == "invalid_shape" and method == "list_questions":
                    results[method] = [{"qid": "not-an-id"}]
                result = results[method]
                if test.mode == "jsonrpc_error" and method == "get_question_properties":
                    body = {"id": 1, "result": None, "error": {"message": "Unknown method"}}
                else:
                    body = {"id": 1, "result": result, "error": None}
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(body).encode())

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever)
        self.thread.start()
        self.url = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.directory.cleanup()

    def run_probe(self, *args):
        return subprocess.run(
            ["bash", str(SCRIPT), *(args or (self.url, "447774", str(self.output)))],
            env={**os.environ, "LS_API_USER": "test-user", "LS_API_PASSWORD": 'test-"password\n'},
            text=True, capture_output=True, timeout=20,
        )

    def test_exports_native_metadata_and_releases_session(self):
        result = self.run_probe(self.url, "447774", str(self.output), "de")
        self.assertEqual(result.returncode, 0, result.stderr)
        export = json.loads(self.output.read_text())
        self.assertTrue(export["report"]["extraction_complete"])
        self.assertEqual(export["language"], "de")
        self.assertEqual(export["questions"][0]["answeroptions"]["A"]["answer"], "First")
        self.assertIn("447774X10X20", export["fieldmap"])
        self.assertNotIn("test-session", self.output.read_text())
        self.assertNotIn("test-user", self.output.read_text())
        self.assertEqual(self.calls[0]["params"], ["test-user", 'test-"password\n'])
        self.assertEqual(self.calls[-1]["method"], "release_session_key")
        self.assertEqual(self.calls[-1]["params"], ["test-session"])
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o600)
        for call in self.calls[1:-1]:
            self.assertEqual(call["params"][0], "test-session")
            if call["method"] in ("list_questions", "get_question_properties"):
                self.assertEqual(call["params"][-1], "de")

    def test_reports_missing_properties(self):
        self.mode = "missing"
        result = self.run_probe()
        self.assertEqual(result.returncode, 2, result.stderr)
        report = json.loads(self.output.read_text())["report"]
        self.assertFalse(report["extraction_complete"])
        self.assertEqual(report["missing_question_properties"], [{"qid": "20", "missing": ["relevance"]}])
        self.assertEqual(self.calls[-1]["method"], "release_session_key")

    def test_request_failures_do_not_create_exports(self):
        for mode in ("disabled", "http_error", "rpc_error", "jsonrpc_error", "invalid_shape"):
            with self.subTest(mode=mode):
                self.mode = mode
                self.calls.clear()
                result = self.run_probe()
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertFalse(self.output.exists())
                self.assertTrue(result.stderr)
                if mode not in ("disabled", "http_error"):
                    self.assertEqual(self.calls[-1]["method"], "release_session_key")

    def test_missing_localized_survey_text_is_reported(self):
        self.mode = "missing_locale"
        result = self.run_probe()
        self.assertEqual(result.returncode, 2, result.stderr)
        report = json.loads(self.output.read_text())["report"]
        self.assertEqual(report["missing_localized_survey_properties"], ["surveyls_title"])

    def test_session_release_failure_is_not_success(self):
        self.mode = "release_error"
        result = self.run_probe()
        self.assertEqual(result.returncode, 1)
        self.assertIn("could not release API session", result.stderr)

    def test_refuses_overwriting_and_insecure_urls(self):
        self.output.write_text("existing")
        result = self.run_probe()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(self.output.read_text(), "existing")
        self.assertFalse(self.calls)
        self.output.unlink()
        for url in ("http://example.org", "http://localhost:80@example.org", "https://user:pass@example.org"):
            with self.subTest(url=url):
                result = self.run_probe(url, "447774", str(self.output))
                self.assertEqual(result.returncode, 1)
                self.assertFalse(self.calls)


if __name__ == "__main__":
    unittest.main()
