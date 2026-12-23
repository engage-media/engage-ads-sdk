#!/usr/bin/env python3
"""Exercise the TV sample through a loopback fixture server on one dedicated test device."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    profile = parser.add_mutually_exclusive_group()
    profile.add_argument('--simulate-fire-tv', action='store_true',
                         help='Exercise the Fire TV code path in a debug build on a dedicated Android TV emulator')
    profile.add_argument('--android-tv', action='store_true', help='Allow a non-Fire Android TV control run')
    parser.add_argument('--probe-omid', action='store_true', help='Require OM events for both ads in the OMID-required pod')
    args = parser.parse_args()
    sdk = Path(os.environ.get('ANDROID_HOME', '/opt/homebrew/share/android-commandlinetools'))
    adb = [str(sdk / 'platform-tools/adb'), '-s', args.serial]

    def device(*command):
        return subprocess.check_output([*adb, *command], text=True).strip()

    fire = 'feature:amazon.hardware.fire_tv' in device('shell', 'pm', 'list', 'features').splitlines()
    api = int(device('shell', 'getprop', 'ro.build.version.sdk'))
    if args.simulate_fire_tv:
        if (fire or device('shell', 'getprop', 'ro.kernel.qemu') != '1' or
                'feature:android.software.leanback' not in device('shell', 'pm', 'list', 'features').splitlines()):
            parser.error('--simulate-fire-tv requires a dedicated Android TV emulator')
    if api < 24 or not (fire or args.android_tv or args.simulate_fire_tv):
        parser.error('Requires a Fire OS device with Android API 24+ or --android-tv for a control run')
    profile_name = 'Fire TV simulation' if args.simulate_fire_tv else 'Fire TV' if fire else 'Android TV control'
    print(profile_name, device('shell', 'getprop', 'ro.product.model'), api, flush=True)
    server = subprocess.Popen(['node', 'contracts/mock-server/server.js', '--port', '0'], cwd=ROOT,
                              stdout=subprocess.PIPE, text=True)
    gradle = ['scripts/android-gradle.sh', ':sample-tv:assembleDebug']
    profile_flags = ['-PengageSimulateFireTv=true'] if args.simulate_fire_tv else []
    forwarded = None
    try:
        origin = server.stdout.readline().strip().split()[-1]
        port = 'tcp:' + origin.rsplit(':', 1)[1]
        device('reverse', '--no-rebind', port, port)
        forwarded = port
        for route, flags in [
            ('openrtb/2.6/pod', []),
            ('openrtb/2.6/pod?media=hls', []),
            ('vast/pod.xml', ['--direct-vast']),
            ('openrtb/2.6/no-fill', ['--expect-no-fill']),
            ('openrtb/2.6/pod', ['--cancel-after-display']),
            ('openrtb/2.6/omid-pod', ['--require-omid'] if args.probe_omid else []),
        ]:
            print(route, *flags, flush=True)
            protocol = 'vast' if route.startswith('vast/') else 'openrtb26'
            subprocess.run([*gradle, *profile_flags, '--quiet', '-PengageSamplePodEndpoint=' + origin + '/' + route,
                            '-PengageSamplePodProtocol=' + protocol], cwd=ROOT, check=True)
            prefix = 'omid-' if 'omid-pod' in route else ''
            subprocess.run([sys.executable, 'scripts/check-android-emulator.py', '--serial', args.serial,
                            '--origin', origin, '--scenario', 'pod', '--remote',
                            '--tracker-id', prefix + 'pod-1', '--tracker-id', prefix + 'pod-2', *flags],
                           cwd=ROOT, check=True)
            with urllib.request.urlopen(origin + '/_inspect', timeout=3) as response:
                state = json.load(response)
            if protocol == 'openrtb26':
                [auction] = state['requests']
                body = auction['body']
                if body['device']['devicetype'] != 3 or 'ifa' in body['device']:
                    raise RuntimeError('Expected anonymous CTV inventory')
                if args.simulate_fire_tv and body['device'].get('lmt') != 1:
                    raise RuntimeError('Expected limited tracking with absent Fire TV settings')
                if body['imp'][0]['video'].get('api') != [7]:
                    raise RuntimeError('Expected the IMA OMID video capability')
            if '--cancel-after-display' in flags:
                if any(n['kind'] == 'complete' for n in state['notices']):
                    raise RuntimeError('Playback continued after Back')
            elif '--expect-no-fill' not in flags:
                for kind in ['impression', 'complete']:
                    ids = [n['id'] for n in state['notices'] if n['kind'] == kind]
                    if ids != [prefix + 'pod-1', prefix + 'pod-2']:
                        raise RuntimeError(f'Unexpected {kind} order or count {ids}')
    finally:
        server.terminate()
        server.wait()
        if forwarded:
            device('reverse', '--remove', forwarded)
            subprocess.run([*gradle, '--quiet'], cwd=ROOT, check=True)


if __name__ == '__main__':
    main()
