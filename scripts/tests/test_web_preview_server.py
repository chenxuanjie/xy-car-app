"""Verify the browser's local same-origin sync path against an isolated HTTP upstream."""

import importlib.util
import json
import threading
import unittest
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.request import Request, urlopen

SCRIPT = Path(__file__).resolve().parents[1] / 'web_preview_server.py'
SPEC = importlib.util.spec_from_file_location('xy_preview', SCRIPT)
preview = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(preview)
WIRE = bytes([12, 0, 0, 0, 16, 120, 0, 1, 0, 0, 0, 0])


class Source(BaseHTTPRequestHandler):
    seen = []

    def do_GET(self):
        self.reply()

    def do_POST(self):
        self.reply()

    def do_DELETE(self):
        self.reply()

    def reply(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', '0')))
        self.seen.append((self.path, dict(self.headers), body))
        stream = self.path.startswith('/powersync/')
        payload = WIRE if stream else json.dumps({'ok': True}).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/vnd.powersync.bson-stream' if stream else 'application/json')
        self.send_header('Set-Cookie', 'should-not-forward=fixture')
        self.send_header('Content-Length', str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *_):
        pass


class QuietPreview(preview.PreviewHandler):
    def log_message(self, *_):
        pass


class PreviewSyncTest(unittest.TestCase):
    def test_scope_binary_stream_upload_budget_and_browser_isolation(self):
        Source.seen = []
        source = ThreadingHTTPServer(('127.0.0.1', 0), Source)
        source_thread = threading.Thread(target=source.serve_forever, daemon=True)
        source_thread.start()
        with TemporaryDirectory(prefix='xy-car-preview-test-') as directory:
            Path(directory, 'index.html').write_text('test site', encoding='utf-8')
            handler = partial(QuietPreview, directory=directory, api_upstream=f'http://127.0.0.1:{source.server_port}')
            server = ThreadingHTTPServer(('127.0.0.1', 0), handler)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            base = f'http://127.0.0.1:{server.server_port}'
            try:
                with urlopen(base, timeout=5) as response:
                    self.assertEqual(response.headers['Cross-Origin-Opener-Policy'], 'same-origin')
                    self.assertEqual(response.headers['Cross-Origin-Embedder-Policy'], 'require-corp')
                for path in ('/assistant', '/settings/account', '/logs'):
                    with urlopen(base + path, timeout=5) as response:
                        self.assertEqual(response.read(), b'test site')
                for path in ('/api/unknown', '/assets/missing', '/missing.js'):
                    with self.assertRaises(HTTPError) as missing:
                        urlopen(base + path, timeout=5)
                    self.assertEqual(missing.exception.code, 404)
                    missing.exception.close()
                for path in ('capabilities', 'datasets'):
                    with urlopen(Request(f'{base}/api/v1/apps/xy_car_app/{path}', headers={'Authorization':'Bearer fixture'}),timeout=5) as response:
                        self.assertIsNone(response.headers.get('Set-Cookie'))
                    self.assertEqual(Source.seen[-1][0], f'/v1/apps/xy_car_app/{path}')
                payload = json.dumps({'payload':'x' * 200_000}).encode()
                with urlopen(Request(f'{base}/api/v1/apps/xy_car_app/sync/upload',data=payload,headers={'Authorization':'Bearer fixture','Content-Type':'application/json','Origin':base}),timeout=5) as response:
                    self.assertEqual(response.status,200)
                self.assertEqual(Source.seen[-1][2],payload)
                headers = {'Authorization':'Token sync-fixture','Cookie':'private=fixture','Content-Type':'application/json','Origin':base,'Accept':'application/vnd.powersync.bson-stream'}
                with urlopen(Request(f'{base}/api/powersync/sync/stream',data=b'{}',headers=headers),timeout=5) as response:
                    self.assertEqual(response.read(),WIRE)
                    self.assertEqual(response.headers['Content-Type'],'application/vnd.powersync.bson-stream')
                    self.assertIsNone(response.headers.get('Set-Cookie'))
                forwarded = {key.lower():value for key,value in Source.seen[-1][1].items()}
                self.assertEqual(forwarded['authorization'],'Token sync-fixture')
                self.assertEqual(forwarded['accept-encoding'],'identity')
                self.assertNotIn('cookie',forwarded)
                for method, suffix in (
                    ('GET', '/health'), ('GET', '/thread/runs/run'),
                    ('POST', '/thread/runs/run/cancel'), ('DELETE', '/thread'),
                ):
                    route = f'/api/v1/apps/xy_car_app/ai/agent{suffix}'
                    headers = {'Authorization':'Bearer fixture','Origin':base,
                               'Cookie':'private=fixture','Content-Type':'application/json'}
                    with urlopen(Request(base + route, method=method,
                                         data=b'{}' if method == 'POST' else None,
                                         headers=headers), timeout=5) as response:
                        self.assertEqual(response.status, 200)
                        self.assertIsNone(response.headers.get('Set-Cookie'))
                    self.assertEqual(Source.seen[-1][0], route.removeprefix('/api'))
                    self.assertNotIn('Cookie', Source.seen[-1][1])
            finally:
                server.shutdown(); server.server_close(); thread.join(timeout=5)
        source.shutdown(); source.server_close(); source_thread.join(timeout=5)


if __name__ == '__main__':
    unittest.main()
