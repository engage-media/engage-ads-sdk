"""Validate OM session ownership independently of VAST completion and billing."""


def check_sessions(measurement, expected):
    events = measurement['events']
    supported = set()
    for row in events:
        payload = row.get('payload') or {}
        if (row['event'] == 'isSupported' and row.get('method') == 'POST'
                and payload.get('kind') == 'isSupported' and payload.get('fixtureId') == row['id']
                and payload.get('detail', {}).get('supported') is True):
            supported.add(row['id'])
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
    if supported != {fixture for fixture, _ in sessions}:
        raise RuntimeError('Missing or mismatched OMID support per creative')


def check_failed_resource(measurement):
    if not any(row['resource'] == 'omid-failure.js' for row in measurement['scriptRequests']):
        raise RuntimeError('IMA never requested the failing verification resource')
    if any(row['event'] == 'impression' for row in measurement['events']):
        raise RuntimeError('Unexpected OM impression for a failed verification script')
