import unittest

from scripts.verify_omid import check_sessions


def event(kind, fixture, session):
    return dict(event=kind, id=fixture, method='POST', payload=dict(
        fixtureId=fixture, kind=kind, detail=dict(adSessionId=session)))


class MeasurementTests(unittest.TestCase):
    def setUp(self):
        self.support = dict(event='isSupported', method='POST', payload=dict(detail=dict(supported=True)))
        self.pod = [event(kind, ad, session) for ad, session in [('first', 'a'), ('second', 'b')]
                    for kind in ('sessionStart', 'impression', 'sessionFinish')]

    def test_one_session_per_creative(self):
        check_sessions(dict(events=[self.support, *self.pod]), 2)
        check_sessions(dict(events=[self.support, *self.pod[:3]]), 1)

    def test_partial_or_duplicate_evidence_fails(self):
        for events in (self.pod, [self.support], [self.support, *self.pod[:-1]],
                       [self.support, *self.pod, self.pod[1]],
                       [self.support, *self.pod[:-1], event('sessionFinish', 'second', 'a')]):
            with self.assertRaises(RuntimeError):
                check_sessions(dict(events=events), 2)

    def test_two_sessions_on_one_creative_cannot_qualify_a_pod(self):
        duplicate = [event(kind, 'first', 'c') for kind in ('sessionStart', 'impression', 'sessionFinish')]
        with self.assertRaises(RuntimeError):
            check_sessions(dict(events=[self.support, *self.pod[:3], *duplicate]), 2)
