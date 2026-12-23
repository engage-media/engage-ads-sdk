#!/usr/bin/env python3
"""Submit a signed bundle for validation. Automatic publication requires explicit opt-in."""
import argparse
import base64
import os
from pathlib import Path
import urllib.error
import urllib.request
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', type=Path)
    parser.add_argument('--automatic', action='store_true', help='Publish automatically after validation')
    args = parser.parse_args()
    mode = 'AUTOMATIC' if args.automatic else 'USER_MANAGED'
    username = os.environ.get('CENTRAL_TOKEN_USERNAME')
    password = os.environ.get('CENTRAL_TOKEN_PASSWORD')
    if not username or not password:
        raise SystemExit('Central token username/password environment variables are required')
    path = args.bundle
    token = base64.b64encode(f'{username}:{password}'.encode()).decode()
    boundary = 'engage-' + uuid.uuid4().hex
    body = (f'--{boundary}\r\nContent-Disposition: form-data; name="bundle"; filename="central-bundle.zip"\r\n'
            'Content-Type: application/octet-stream\r\n\r\n').encode() + path.read_bytes() + f'\r\n--{boundary}--\r\n'.encode()
    request = urllib.request.Request(
        f'https://central.sonatype.com/api/v1/publisher/upload?publishingType={mode}', data=body,
        headers={'Authorization': f'Bearer {token}', 'Content-Type': f'multipart/form-data; boundary={boundary}'},
        method='POST')
    # Deliberately no automatic retry: a timed-out upload might already exist.
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            deployment = response.read().decode().strip()
    except urllib.error.HTTPError as exc:
        raise SystemExit(f'Central upload failed with HTTP {exc.code}; no automatic retry') from None
    except urllib.error.URLError:
        raise SystemExit('Central upload outcome is uncertain; inspect the portal before retrying') from None
    print(f'Central accepted deployment {deployment} in {mode} mode. Check the portal for final status.')


if __name__ == '__main__':
    main()
