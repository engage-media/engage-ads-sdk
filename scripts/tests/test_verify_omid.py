import unittest

from scripts.verify_omid import check_failed_resource, check_sessions


def event(kind, fixture, session):
    return dict(event=kind, id=fixture, method='POST', payload=dict(
        fixtureId=fixture, kind=kind, detail=dict(adSessionId=session)))


class MeasurementTests(unittest.TestCase):
    def setUp(self):
        self.support = [dict(event='isSupported', id=ad, method='POST', payload=dict(
            kind='isSupported', fixtureId=ad, detail=dict(supported=True))) for ad in ('first', 'second')]
        self.pod = [event(kind, ad, session) for ad, session in [('first', 'a'), ('second', 'b')]
                    for kind in ('sessionStart', 'impression', 'sessionFinish')]

    def test_one_session_per_creative(self):
        check_sessions(dict(events=[*self.support, *self.pod]), 2)
        check_sessions(dict(events=[self.support[0], *self.pod[:3]]), 1)

    def test_partial_or_duplicate_evidence_fails(self):
        for events in (self.pod, self.support, [self.support[0], *self.pod], [*self.support, *self.pod[:-1]],
                       [*self.support, *self.pod, self.pod[1]],
                       [*self.support, *self.pod[:-1], event('sessionFinish', 'second', 'a')]):
            with self.assertRaises(RuntimeError):
                check_sessions(dict(events=events), 2)

    def test_two_sessions_on_one_creative_cannot_qualify_a_pod(self):
        duplicate = [event(kind, 'first', 'c') for kind in ('sessionStart', 'impression', 'sessionFinish')]
        with self.assertRaises(RuntimeError):
            check_sessions(dict(events=[self.support[0], *self.pod[:3], *duplicate]), 2)

    def test_failed_verifier_requires_download_and_no_impression(self):
        request = dict(resource='omid-failure.js')
        check_failed_resource(dict(scriptRequests=[request], events=[]))
        for data in (dict(scriptRequests=[], events=[]), dict(scriptRequests=[request], events=self.pod)):
            with self.assertRaises(RuntimeError):
                check_failed_resource(data)
