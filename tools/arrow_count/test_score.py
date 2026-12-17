import unittest

import score


class ScoreTest(unittest.TestCase):
    def test_metrics(self):
        m = score.metrics([(9, 9), (7, 6), (5, 8), (0, 0)])
        self.assertEqual(m['n'], 4)
        self.assertAlmostEqual(m['exact'], 0.5)
        self.assertAlmostEqual(m['within1'], 0.75)
        self.assertAlmostEqual(m['far'], 0.25)
        self.assertAlmostEqual(m['mae'], 1.0)
        self.assertAlmostEqual(m['bias'], 0.5)

    def test_join_and_view(self):
        labels = [dict(file='a.jpg', discipline='qalqan', true_hits='7', notes='synthetic;view=side'),
                  dict(file='b.jpg', discipline='puta', true_hits='3', view='front'),
                  dict(file='c.jpg', discipline='puta', true_hits='1')]
        preds = [dict(file='a.jpg', predicted_hits='7'), dict(file='b.jpg', predicted_hits='4'),
                 dict(file='c.jpg', predicted_hits='')]
        rows, missing = score.join(labels, preds)
        self.assertEqual([r['view'] for r in rows], ['side', 'front'])
        self.assertEqual(missing, ['c.jpg'])
        rep = score.build_report(rows, missing)
        self.assertIn('НЕ проходит', rep)
        self.assertIn('| b.jpg | 3 | 4 | front |', rep)

    def test_pass(self):
        rows = [dict(file=f'{i}.jpg', discipline='q', view='-', true=5, pred=5, confidence='') for i in range(10)]
        self.assertIn('ПРОХОДИТ', score.build_report(rows, []))


if __name__ == '__main__':
    unittest.main()
