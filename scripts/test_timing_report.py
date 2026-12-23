import io
import unittest

from timing_report import read_samples, rows, summary


class ReportTest(unittest.TestCase):
    header = "run,kind,event,elapsed_s,device,error_ms\n"

    def test_nearest_rank(self):
        self.assertEqual(summary(range(-1, -21, -1)), (20, 10.5, 19, 20))

    def test_signs_spreads_and_omissions(self):
        samples = read_samples(io.StringIO(
            self.header +
            "one,simulated,steady,0,b,-4\n"
            "one,simulated,steady,0,c,7\n"
            "one,simulated,steady,3600,b,-2\n"
        ))
        first, second, group = rows(samples, 2)
        self.assertEqual(first[5:], (2, 3, 4, 4, -3, 2, 0))
        self.assertEqual(second[5:], (1, 7, 7, 7, 7, None, 1))
        self.assertEqual(group[5:], (1, 11, 11, 11, None, None, 1))

    def test_invalid_records(self):
        bad = "r,simulated,x,0,b,nan\n"
        repeated = "r,simulated,x,0,b,1\n" * 2
        for body in (bad, "", repeated):
            with self.assertRaises(ValueError):
                read_samples(io.StringIO(self.header + body))


if __name__ == "__main__":
    unittest.main()
