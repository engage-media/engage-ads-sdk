#!/usr/bin/env python3
"""Run real IMA playback in a Debug demo on a disposable simulator."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import urllib.request
import uuid

from verify_omid import check_failed_resource, check_sessions

ROOT = Path(__file__).resolve().parents[1]


def sim(*args):
    return subprocess.check_output(['xcrun', 'simctl', *args], text=True).strip()


def check(device, bundle, origin, mode, scenario):
    def inspect():
        with urllib.request.urlopen(origin + '/_inspect', timeout=3) as response:
            return json.load(response)

    with urllib.request.urlopen(origin + '/_reset', data=b'', timeout=3):
        pass
    env = dict(os.environ, SIMCTL_CHILD_ENGAGE_VIDEO_TEST=mode,
               SIMCTL_CHILD_ENGAGE_AD_ENDPOINT=origin + '/openrtb/2.6/' + scenario)
    if scenario == 'test-mode':
        env['SIMCTL_CHILD_ENGAGE_TEST_MODE'] = '1'
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / 'app.log'
        with output.open('wb') as log:
            process = subprocess.Popen(['xcrun', 'simctl', 'launch', '--console-pty', '--terminate-running-process',
                                        device, bundle], env=env, stdout=log, stderr=subprocess.STDOUT)
            try:
                deadline = time.monotonic() + 35
                displayed = None
                while time.monotonic() < deadline:
                    events = [line.split()[1].split('(')[0] for line in output.read_text(errors='replace').splitlines()
                              if line.startswith('EngageVideo ') and len(line.split()) > 1]
                    if 'displayed' in events and displayed is None:
                        displayed = time.monotonic()
                    if 'breakCompleted' in events or 'error' in events:
                        break
                    if mode in ('destroy', 'cancel') and displayed and time.monotonic() - displayed > 4:
                        break
                    if process.poll() is not None:
                        raise RuntimeError(f'{mode} exited early with events {events}')
                    time.sleep(0.15)
                else:
                    raise RuntimeError(f'{mode} timed out with events {events}')
                time.sleep(3 if scenario.startswith("omid-") else 0.5)
                state = inspect()
                notices = state['notices']
                if scenario.startswith('omid-'):
                    print('OMID scripts', len(state['measurement']['scriptRequests']), 'events',
                          [(x['id'], x['event']) for x in state['measurement']['events']], flush=True)
                    if scenario == 'omid-failure':
                        check_failed_resource(state['measurement'])
                    elif mode != 'pod':
                        check_sessions(state['measurement'], 1)
                for line in output.read_text(errors='replace').splitlines():
                    if line.startswith("EngageVideo error"):
                        print(line, flush=True)
            finally:
                subprocess.run(['xcrun', 'simctl', 'terminate', device, bundle], check=False)
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()

    billing = sum(n['kind'] == 'burl' for n in notices)
    completions = [n['id'] for n in notices if n['kind'] == 'complete']
    print(mode, scenario, events, 'billing', billing, 'complete', completions, flush=True)
    if scenario == 'test-mode':
        expected = ([] if mode == 'pod' else ['ready']) + ['loaded', 'displayed', 'adCompleted', 'breakCompleted']
        if events != expected or state['requests'] or notices:
            raise RuntimeError('Test mode must play one sample without an auction, billing or reward')
        return
    if mode == 'pod':
        expected = ['loaded', 'displayed', 'adCompleted', 'loaded', 'adCompleted', 'breakCompleted']
        trackers = ['pod-1', 'pod-2']
    elif mode == 'reject':
        expected, trackers = ['error'], []
    else:
        expected, trackers = ['ready', 'loaded', 'displayed'], []
        if mode == 'hide':
            expected.append('error')
        elif mode not in ('destroy', 'cancel'):
            trackers = ['linear-1']
            expected += ['adCompleted', 'rewardEarned', 'breakCompleted']
    if mode == 'denied':
        expected = ['ready', 'loaded', 'displayed', 'adCompleted', 'error']
    if scenario.startswith('omid-'):
        trackers = ['omid-' + t for t in trackers] if mode == 'pod' else [scenario + '-1']
    if mode == 'reject' and any(n['kind'] == 'nurl' for n in notices):
        raise RuntimeError('Rejected pod dispatched a win notice')
    if events != expected or billing != int(mode != 'reject') or completions != trackers:
        raise RuntimeError(f'{mode} unexpected video lifecycle or tracking')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', type=Path, required=True)
    parser.add_argument('--test-mode-only', action='store_true')
    parser.add_argument('--device', help='Existing dedicated test device, left booted')
    args = parser.parse_args()
    tv = args.app.name == 'EngageTVExample.app'
    platform = 'tvOS' if tv else 'iOS'
    bundle = 'com.engage.example.' + ('tv' if tv else 'mobile')
    server = subprocess.Popen(['node', 'contracts/mock-server/server.js', '--port', '0'], cwd=ROOT,
                              stdout=subprocess.PIPE, text=True)
    device = args.device
    try:
        origin = server.stdout.readline().strip().split()[-1]
        if not device:
            devices = json.loads(sim('list', 'devices', 'available', '--json'))['devices']
            runtime, model = next((runtime, item['deviceTypeIdentifier']) for runtime, items in devices.items()
                                  if f'.{platform}-' in runtime for item in items
                                  if tv or item['name'].startswith('iPhone'))
            device = sim('create', f'Engage-{uuid.uuid4()}', model, runtime)
        sim('bootstatus', device, '-b')
        sim('install', device, str(args.app.resolve()))
        cases = [('pod', 'pod'), ('pod', 'pod?media=hls'), ('pod', 'omid-pod?optional=1')] if tv else [
            ('reward', 'rewarded'), ('reward', 'rewarded?media=hls'), ('reject', 'pod'),
            ('destroy', 'rewarded'), ('hide', 'rewarded'), ('cancel', 'rewarded'),
            ('verified', 'rewarded'), ('denied', 'rewarded'), ('reward', 'omid-inline'), ('reward', 'omid-failure')]
        check(device, bundle, origin, 'pod' if tv else 'verified', 'test-mode')
        if args.test_mode_only:
            return
        for mode, scenario in cases:
            check(device, bundle, origin, mode, scenario)
    finally:
        server.terminate()
        server.wait()
        if device and not args.device:
            sim('delete', device)


if __name__ == '__main__':
    main()
