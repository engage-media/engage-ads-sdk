"""Validate OM session ownership independently of VAST completion and billing."""


def check_sessions(measurement, expected):
    events = measurement['events']
    if not any(row['event'] == 'isSupported' and row.get('method') == 'POST'
               and (row.get('payload') or {}).get('detail', {}).get('supported') is True
               for row in events):
        raise RuntimeError('Verification client did not report OMID support')
    sessions = None
    for event in ('sessionStart', 'impression', 'sessionFinish'):
        pairs = []
        for row in events:
            if row['event'] != event or row.get('method') != 'POST':
                continue
            payload = row.get('payload') or {}
            session = payload.get('detail', {}).get('adSessionId')
            if session and payload.get('kind') == event and payload.get('fixtureId') == row['id']:
                pairs.append((row['id'], session))
        if (len(pairs) != expected or len({session for _, session in pairs}) != expected
                or len({fixture for fixture, _ in pairs}) != expected):
            raise RuntimeError(f'Expected one OMID {event} per creative across {expected} sessions, got {len(pairs)}')
        if sessions is not None and set(pairs) != sessions:
            raise RuntimeError(f'OMID session mismatch at {event}')
        sessions = set(pairs)
