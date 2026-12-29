#!/usr/bin/env python3
"""Check the installed Engage WebView example on a dedicated Vega device."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import time
import urllib.request

from verify_omid import check_sessions

ROOT = Path(__file__).resolve().parents[1]
ORIGIN = 'http://127.0.0.1:8794'
APP = 'com.engage.example.vegatv.main'


def run_case(device, scenario, expected, billing, remote=False):
    def app(action):
        subprocess.run(['vega', 'device', action + '-app', '-d', device, '-a', APP], check=action == 'launch')

    def press(key):
        subprocess.run(['vega', 'device', 'run-cmd', '-d', device, '-c', 'inputd-cli button_press KEY_' + key], check=True)

    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / 'server.log'
        def events():
            return [line.split()[1] for line in output.read_text().splitlines() if line.startswith('EngageTV ')]

        def wait(names, seconds=15):
            deadline = time.monotonic() + seconds
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    raise RuntimeError(output.read_text())
                sequence = events()
                if sequence and any(name in sequence for name in names):
                    return
                time.sleep(0.1)
            raise RuntimeError(f'{scenario} timed out waiting for {names}, saw {sequence}')

        # The CLI can take longer than a two-second creative to deliver Back.
        command = ['node', 'vega/demo-server.mjs'] + ([] if remote and scenario != 'back' else [scenario])
        app('terminate')
        with output.open('wb') as log:
            process = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
            try:
                time.sleep(0.25)
                if process.poll() is not None:
                    raise RuntimeError(output.read_text())
                app('launch')
                wait(['ready', 'loaded', 'noFill', 'error'])
                if remote:
                    press('ENTER')
                    wait(['loaded'])
                    time.sleep(1)
                    press('ENTER')
                    if scenario == 'back':
                        wait(['displayed', 'firstQuartile'])
                        press('BACK')
                wait(['noFill', 'error', 'dismissed', 'breakCompleted', 'imaUnavailable'], 70)
                time.sleep(4 if scenario in ('back', 'verification', 'omid') else 0.5)
                with urllib.request.urlopen(ORIGIN + '/_inspect', timeout=3) as response:
                    state = json.load(response)
                sequence = events()
                notices = [n['kind'] for n in state['notices'] if n['kind'] in ('burl', 'nurl')]
                print(scenario, sequence, notices, flush=True)
                lifecycle = [name for name in sequence if name in ('loaded', 'displayed', 'adCompleted',
                             'noFill', 'error', 'dismissed', 'breakCompleted', 'imaUnavailable')]
                if lifecycle != expected or notices != (['nurl', 'burl'] if billing else []):
                    raise RuntimeError(f'{scenario} unexpected lifecycle or notices')
                if sequence.count('impression') != expected.count('adCompleted') + int(scenario == 'back'):
                    raise RuntimeError(f'{scenario} unexpected IMA impression count')
                if scenario == 'test-mode' and (state['requests'] or state['notices']):
                    raise RuntimeError('Test mode contacted the configured ad server')
                if scenario in ('verification', 'omid'):
                    measurement = state['measurement']
                    print('OMID scripts', len(measurement['scriptRequests']), 'events',
                          [(row['id'], row['event']) for row in measurement['events']], flush=True)
                    check_sessions(measurement, 2)
                for auction in state['requests']:
                    body = auction['body']
                    video = body['imp'][0]['video']
                    if (body['device']['devicetype'] != 3 or 'ifa' in body['device'] or
                            video.get('api') != [7] or video.get('skip') != 0 or video['mimes'] != ['video/mp4']):
                        raise RuntimeError('Incorrect Vega inventory')
            finally:
                process.terminate()
                process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', default='VirtualDevice')
    parser.add_argument('--google', action='store_true', help='Also use Google public IMA test tags')
    args = parser.parse_args()
    pod = ['loaded', 'displayed', 'adCompleted', 'adCompleted', 'breakCompleted']
    run_case(args.device, 'test-mode', ['loaded', 'displayed', 'adCompleted', 'breakCompleted'], False)
    run_case(args.device, 'pod', pod, True, remote=True)
    run_case(args.device, 'back', ['loaded', 'displayed', 'dismissed'], True, remote=True)
    run_case(args.device, 'direct', pod, False)
    run_case(args.device, 'empty', ['noFill'], False)
    for scenario in ('omid', 'verification'):
        run_case(args.device, scenario, pod, True)
    for scenario in ('malformed', 'hls', 'skip'):
        run_case(args.device, scenario, ['error'], False)
    run_case(args.device, 'error', ['loaded', 'error'], False)
    if args.google:
        for scenario in ('google', 'redirect'):
            run_case(args.device, scenario, ['loaded', 'displayed', 'adCompleted', 'breakCompleted'], False)


if __name__ == '__main__':
    main()
