#!/usr/bin/env python3
"""Send the multiplayer host's Knox Scanner journal to Discord."""
import argparse
import getpass
import http.client
import json
import math
import os
import sys
import time
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit


def post(webhook, line):
    # Ask Discord to confirm the message was saved before we commit the cursor.
    query = dict(parse_qsl(webhook.query))
    query['wait'] = 'true'
    path = webhook.path + '?' + urlencode(query)
    connection_type = (http.client.HTTPSConnection if webhook.scheme == 'https'
                       else http.client.HTTPConnection)
    backoff = 2
    while True:
        connection = connection_type(webhook.hostname, webhook.port, timeout=30)
        try:
            connection.request('POST', path, line, {
                'Content-Type': 'application/json; charset=utf-8',
                'User-Agent': 'KnoxScanner host relay',
            })
            response = connection.getresponse()
            if 200 <= response.status < 300:
                response.read()
                return
            if response.status == 429:
                delay = response.getheader('Retry-After')
                if delay is None:
                    try:
                        delay = json.loads(response.read()).get('retry_after')
                    except (ValueError, AttributeError):
                        delay = None
                try:
                    delay = float(delay)
                except (TypeError, ValueError):
                    delay = backoff
                if not math.isfinite(delay) or delay < 0:
                    delay = backoff
            elif 500 <= response.status < 600:
                delay = backoff
            else:
                raise SystemExit(f'Discord returned HTTP {response.status}. The event is still queued.')
        except (OSError, http.client.HTTPException):
            delay = backoff
        finally:
            connection.close()
        print(f'Delivery pending. Retrying in {delay:g} seconds.', file=sys.stderr, flush=True)
        time.sleep(delay)
        backoff = min(backoff * 2, 60)


def follow(feed, webhook):
    print(f'Watching {feed}', flush=True)
    while not feed.exists():
        time.sleep(1)
    cursor = feed.with_name(feed.name + '.cursor')
    temporary = feed.with_name(feed.name + '.cursor.tmp')
    with feed.with_name(feed.name + '.cursor.lock').open('ab') as lock:
        try:
            if os.name == 'nt':
                import msvcrt
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise SystemExit('Another host relay owns this journal.') from None
        offset = int(cursor.read_text()) if cursor.exists() else 0
        while True:
            try:
                stream = feed.open('rb')
            except FileNotFoundError:
                time.sleep(1)
                continue
            with stream:
                if os.fstat(stream.fileno()).st_size < offset:
                    offset = 0
                stream.seek(offset)
                for line in stream:
                    if not line.endswith(b'\n'):
                        break
                    post(webhook, line.rstrip(b'\r\n'))
                    offset = stream.tell()
                    temporary.write_text(str(offset))
                    temporary.replace(cursor)
            time.sleep(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cachedir', type=Path, default=Path.home() / 'Zomboid',
                        help="the server's Zomboid cache directory")
    args = parser.parse_args()
    secret = os.environ.get('KNOX_SCANNER_WEBHOOK')
    if not secret:
        if not sys.stdin.isatty():
            parser.exit(1, 'Set KNOX_SCANNER_WEBHOOK in the host environment or run in a terminal.\n')
        secret = getpass.getpass('Discord webhook URL: ')
    try:
        webhook = urlsplit(secret.strip())
        valid = (webhook.hostname and webhook.path and not webhook.username and
                 (webhook.scheme == 'https' or
                  (webhook.scheme == 'http' and webhook.hostname in ('127.0.0.1', '::1', 'localhost'))))
        webhook.port  # Validate the port before entering the retry loop.
    except ValueError:
        valid = False
    if not valid:
        parser.exit(1, 'Invalid webhook URL.\n')
    follow(args.cachedir.expanduser() / 'Lua' / 'KnoxScannerServer.txt', webhook)


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
