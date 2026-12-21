import unittest
from live_probe import invalid_token_rejections_observed


class ProbeResultTests(unittest.TestCase):
    def test_requires_explicit_invalid_device_reasons_on_both_paths(self):
        log = "\n".join("APNs rejected a " + kind + " notification (HTTP 400, reason BadDeviceToken)"
                        for kind in ("alert", "voip"))
        self.assertTrue(invalid_token_rejections_observed(log))
        self.assertFalse(invalid_token_rejections_observed(log.splitlines()[0]))

    def test_topic_permission_failures_and_ambiguous_old_logs_do_not_pass(self):
        for suffix in ("HTTP 400", "HTTP 400, reason TopicDisallowed", "HTTP 400, reason BadTopic"):
            log = "\n".join("APNs rejected a " + kind + " notification (" + suffix + ")"
                            for kind in ("alert", "voip"))
            self.assertFalse(invalid_token_rejections_observed(log))
