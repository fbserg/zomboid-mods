import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


COMPANION = Path(__file__).resolve().parents[1] / 'companion'


class Relay(unittest.TestCase):
    def exercise(self, command):
        requests = []
        done = threading.Event()
        token = 'private-test-token'

        class Webhook(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_POST(self):
                body = self.rfile.read(int(self.headers['Content-Length']))
                requests.append((body, time.monotonic(), self.headers['Content-Type']))
                count = len(requests)
                if count == 1:
                    self.send_response(429)
                    self.send_header('Retry-After', '1')
                    self.end_headers()
                elif count == 2:
                    self.send_response(429)
                    self.end_headers()
                    self.wfile.write(b'{"retry_after":0.35}')
                elif count == 5:
                    self.send_response(503)
                    self.end_headers()
                    self.wfile.write(token.encode())
                    done.set()
                else:
                    self.send_response(204)
                    self.end_headers()

        with tempfile.TemporaryDirectory() as home, ThreadingHTTPServer(('127.0.0.1', 0), Webhook) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            folder = Path(home) / 'Zomboid/Lua'
            folder.mkdir(parents=True)
            feed = folder / 'KnoxScanner.txt'
            feed.write_text('{"historical":true}\n')
            url = f'http://127.0.0.1:{server.server_port}/{token}'
            proc = subprocess.Popen(command + [url], env={**os.environ, 'HOME': home, 'USERPROFILE': home},
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
            try:
                # Both followers start at EOF and check for appended lines once per second.
                time.sleep(2.5)
                rows = [json.dumps({'content': value, 'allowed_mentions': {'parse': []}}, ensure_ascii=False).encode()
                        for value in ['Renée 📡', 'Étienne', 'François', 'unused']]
                with feed.open('ab') as file:
                    file.write(b'\n'.join(rows) + b'\n')
                self.assertTrue(done.wait(15), 'Relay failed to deliver the queued lines')
                output, _ = proc.communicate(timeout=5)
                self.assertNotEqual(proc.returncode, 0)
            finally:
                if proc.poll() is None:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.communicate()
                server.shutdown()
            self.assertEqual([r[0] for r in requests], [rows[0], rows[0], *rows[:3]])
            self.assertGreaterEqual(requests[1][1] - requests[0][1], 0.99)
            self.assertGreaterEqual(requests[2][1] - requests[1][1], 0.34)
            self.assertTrue(all('utf-8' in r[2].lower() for r in requests))
            self.assertNotIn(token.encode(), output)
            self.assertNotIn('Renée'.encode(), output)

    def test_bash_relay(self):
        self.exercise(['bash', str(COMPANION / 'to-discord.sh')])

    @unittest.skipUnless(shutil.which('pwsh'), 'PowerShell unavailable')
    def test_powershell_relay(self):
        self.exercise(['pwsh', '-NoProfile', '-File', str(COMPANION / 'to-discord.ps1')])

    def test_host_journal_resumes_after_restart(self):
        self.exercise_host([sys.executable, str(COMPANION / 'host-relay.py'), '--cachedir'])

    @unittest.skipUnless(shutil.which('pwsh'), 'PowerShell unavailable')
    def test_powershell_host_journal(self):
        self.exercise_host(['pwsh', '-NoProfile', '-File', str(COMPANION / 'to-discord.ps1'),
                            '-ServerJournal', '-CacheDir'])

    def exercise_host(self, command):
        requests = []
        bodies = [json.dumps({'content': name}, ensure_ascii=False).encode()
                  for name in ['Renée 📡', 'François', 'Chloé']]
        secret_path = 'disposable-test-webhook'
        finished = threading.Event()

        class Webhook(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_POST(self):
                requests.append((self.rfile.read(int(self.headers['Content-Length'])),
                                 self.path, time.monotonic()))
                status = {1: 429, 2: 429, 4: 503, 5: 403}.get(len(requests), 200)
                self.send_response(status)
                if len(requests) == 1:
                    self.send_header('Retry-After', '1')
                self.end_headers()
                if len(requests) == 2:
                    self.wfile.write(b'{"retry_after":0.3}')
                if len(requests) == 7:
                    finished.set()

        with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(('127.0.0.1', 0), Webhook) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            cache = Path(tmp) / 'custom server directory'
            feed = cache / 'Lua/KnoxScannerServer.txt'
            args = command + [str(cache)]
            environ = {**os.environ, 'KNOX_SCANNER_WEBHOOK': f'http://127.0.0.1:{server.server_port}/{secret_path}'}
            try:
                with subprocess.Popen(args, env=environ, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
                    try:
                        self.assertIn(str(feed).encode(), proc.stdout.readline())
                        feed.parent.mkdir(parents=True)
                        (feed.parent / 'KnoxScanner.txt').write_text('{"content":"local only"}\n')
                        feed.write_bytes(b'\n'.join(bodies[:2]) + b'\n' + bodies[2][:10])
                        output, _ = proc.communicate(timeout=10)
                        self.assertNotEqual(proc.returncode, 0)
                    finally:
                        proc.kill()
                self.assertEqual([r[0] for r in requests], [bodies[0]] * 3 + [bodies[1]] * 2)
                self.assertNotIn(secret_path.encode(), output)
                self.assertNotIn(bodies[0], output)
                self.assertGreaterEqual(requests[1][2] - requests[0][2], 0.99)
                self.assertGreaterEqual(requests[2][2] - requests[1][2], 0.29)
                with subprocess.Popen(args, env=environ, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
                    try:
                        self.assertFalse(finished.wait(1.3), 'Relay sent an incomplete event')
                        with feed.open('ab') as journal:
                            journal.write(bodies[2][10:] + b'\n')
                        self.assertTrue(finished.wait(7))
                    finally:
                        proc.kill()
                        proc.communicate()
                self.assertEqual([r[0] for r in requests[5:]], bodies[1:])
                self.assertTrue(all(r[1] == '/' + secret_path + '?wait=true' for r in requests))
            finally:
                server.shutdown()
