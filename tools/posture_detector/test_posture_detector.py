import importlib.util
import sys
import types
from pathlib import Path


class FakeArray(list):
    def sum(self):
        return sum(self)

    def __truediv__(self, value):
        return FakeArray([item / value for item in self])


fake_cv2 = types.SimpleNamespace(CAP_AVFOUNDATION=0)
fake_mediapipe = types.SimpleNamespace(solutions=types.SimpleNamespace(pose=None))
fake_numpy = types.SimpleNamespace(
    array=lambda values, dtype=None: FakeArray(values),
    clip=lambda value, lower, upper: max(lower, min(upper, value)),
    float=float,
)
sys.modules.setdefault("cv2", fake_cv2)
sys.modules.setdefault("mediapipe", fake_mediapipe)
sys.modules.setdefault("numpy", fake_numpy)

MODULE_PATH = Path(__file__).with_name("posture_detector.py")
spec = importlib.util.spec_from_file_location("posture_detector", MODULE_PATH)
posture_detector = importlib.util.module_from_spec(spec)
assert spec.loader is not None
sys.modules[spec.name] = posture_detector
spec.loader.exec_module(posture_detector)


def test_distance_score_penalizes_close_user():
    scorer = posture_detector.PoseScorer.__new__(posture_detector.PoseScorer)
    baseline = {
        "face_scale": 0.12,
        "shoulder_width": 0.25,
        "torso_height": 0.32,
    }

    score = posture_detector.PoseScorer.distance_score(
        scorer,
        face_scale=0.22,
        shoulder_width=0.44,
        torso_height=0.50,
        baseline=baseline,
    )

    assert score < 65


def test_aggregate_absence_is_neutral():
    reading = posture_detector.aggregate([], None)

    assert reading.status == "absent"
    assert reading.score == 100
    assert reading.personVisible is False


def test_primary_issue_prefers_too_close():
    scorer = posture_detector.PoseScorer.__new__(posture_detector.PoseScorer)
    metrics = posture_detector.Metrics(
        posture_score=55,
        head_tilt_score=1,
        neck_vertical_score=1,
        shoulder_level_score=1,
        shoulder_roll_score=1,
        spine_alignment_score=1,
        head_rotation_score=1,
        head_side_tilt_score=1,
        neck_angle=0,
        shoulder_vertical_delta=0,
        shoulder_roll_delta=0,
        spine_angle=0,
        head_side_tilt_delta=0,
        face_scale=0.22,
        shoulder_width=0.44,
        torso_height=0.50,
        distance_score=55,
        confidence=1,
    )

    assert posture_detector.PoseScorer.primary_issue(scorer, metrics, None) == "tooClose"


def test_primary_issue_flags_neck_forward_angle():
    scorer = posture_detector.PoseScorer.__new__(posture_detector.PoseScorer)
    metrics = posture_detector.Metrics(
        posture_score=70,
        head_tilt_score=1,
        neck_vertical_score=1,
        shoulder_level_score=1,
        shoulder_roll_score=1,
        spine_alignment_score=1,
        head_rotation_score=1,
        head_side_tilt_score=1,
        neck_angle=31,
        shoulder_vertical_delta=0,
        shoulder_roll_delta=0,
        spine_angle=0,
        head_side_tilt_delta=0,
        face_scale=0.12,
        shoulder_width=0.25,
        torso_height=0.32,
        distance_score=100,
        confidence=1,
    )

    assert posture_detector.PoseScorer.primary_issue(scorer, metrics, None) == "headForward"


def test_primary_issue_flags_slouching_spine_angle():
    scorer = posture_detector.PoseScorer.__new__(posture_detector.PoseScorer)
    metrics = posture_detector.Metrics(
        posture_score=70,
        head_tilt_score=1,
        neck_vertical_score=1,
        shoulder_level_score=1,
        shoulder_roll_score=1,
        spine_alignment_score=1,
        head_rotation_score=1,
        head_side_tilt_score=1,
        neck_angle=0,
        shoulder_vertical_delta=0,
        shoulder_roll_delta=0,
        spine_angle=16,
        head_side_tilt_delta=0,
        face_scale=0.12,
        shoulder_width=0.25,
        torso_height=0.32,
        distance_score=100,
        confidence=1,
    )

    assert posture_detector.PoseScorer.primary_issue(scorer, metrics, None) == "slouching"
