#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import math
import sys
import time
from dataclasses import asdict, dataclass
from typing import Any, Optional

try:
    import cv2
    import mediapipe as mp
    import numpy as np
except Exception as exc:  # pragma: no cover - exercised in user environments
    print(
        json.dumps(
            {
                "type": "error",
                "code": "missing_dependency",
                "message": f"Install helper dependencies: {exc}",
            }
        ),
        flush=True,
    )
    sys.exit(12)


CAMERA_BACKEND = cv2.CAP_AVFOUNDATION if sys.platform == "darwin" else 0
WEIGHTS = np.array([0.20, 0.20, 0.15, 0.15, 0.15, 0.10, 0.05], dtype=float)
WEIGHTS = WEIGHTS / WEIGHTS.sum()
TOO_CLOSE_SCORE_THRESHOLD = 65
NECK_FORWARD_DEG = 30
SLOUCHING_SPINE_DEG = 15
SHOULDER_SCORE_THRESHOLD = 0.65
HEAD_TILT_SCORE_THRESHOLD = 0.70


@dataclass
class Metrics:
    posture_score: float
    head_tilt_score: float
    neck_vertical_score: float
    shoulder_level_score: float
    shoulder_roll_score: float
    spine_alignment_score: float
    head_rotation_score: float
    head_side_tilt_score: float
    neck_angle: float
    shoulder_vertical_delta: float
    shoulder_roll_delta: float
    spine_angle: float
    head_side_tilt_delta: float
    face_scale: float
    shoulder_width: float
    torso_height: float
    distance_score: float
    confidence: float


@dataclass
class Reading:
    type: str
    status: str
    score: int
    primaryIssue: str
    confidence: float
    personVisible: bool
    metrics: dict[str, float]


def point(points: np.ndarray, landmark: Any) -> np.ndarray:
    return points[int(landmark.value)]


def angle_between(v1: np.ndarray, v2: np.ndarray) -> float:
    n1 = np.linalg.norm(v1)
    n2 = np.linalg.norm(v2)
    if n1 < 1e-6 or n2 < 1e-6:
        return 0.0
    dot = np.clip(np.dot(v1 / n1, v2 / n2), -1.0, 1.0)
    return float(np.degrees(np.arccos(dot)))


def clamp(value: float, lower: float = 0.0, upper: float = 1.0) -> float:
    return float(max(lower, min(upper, value)))


class PoseScorer:
    def __init__(self, model_complexity: int = 1) -> None:
        self.mp_pose = mp.solutions.pose
        self.pose = self.mp_pose.Pose(
            min_detection_confidence=0.5,
            min_tracking_confidence=0.5,
            model_complexity=model_complexity,
        )
        self.ideal_vertical = np.array([0.0, -1.0, 0.0])
        self._clahe = cv2.createCLAHE(clipLimit=3.0, tileGridSize=(8, 8))

    def close(self) -> None:
        self.pose.close()

    def preprocess(self, frame: np.ndarray) -> np.ndarray:
        frame = cv2.resize(frame, (960, 540))
        lab = cv2.cvtColor(frame, cv2.COLOR_BGR2LAB)
        l_channel, a, b = cv2.split(lab)
        enhanced = self._clahe.apply(l_channel)
        return cv2.cvtColor(cv2.merge([enhanced, a, b]), cv2.COLOR_LAB2BGR)

    def process(self, frame: np.ndarray, baseline: Optional[dict[str, float]]) -> Optional[Reading]:
        frame = self.preprocess(frame)
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        results = self.pose.process(rgb)
        if not results.pose_landmarks:
            return None

        points = np.array([[lm.x, lm.y, lm.z] for lm in results.pose_landmarks.landmark])
        metrics = self.metrics(points, baseline)
        issue = self.primary_issue(metrics, baseline)
        status = "good" if metrics.posture_score >= 65 and issue == "unknown" else "drifting"
        return Reading(
            type="reading",
            status=status,
            score=int(round(metrics.posture_score)),
            primaryIssue=issue,
            confidence=metrics.confidence,
            personVisible=True,
            metrics=asdict(metrics),
        )

    def metrics(self, points: np.ndarray, baseline: Optional[dict[str, float]]) -> Metrics:
        lm = self.mp_pose.PoseLandmark
        nose = point(points, lm.NOSE)
        ears = np.array([point(points, lm.LEFT_EAR), point(points, lm.RIGHT_EAR)])
        shoulders = np.array([point(points, lm.LEFT_SHOULDER), point(points, lm.RIGHT_SHOULDER)])
        hips = np.array([point(points, lm.LEFT_HIP), point(points, lm.RIGHT_HIP)])

        mid_ear = ears.mean(axis=0)
        mid_shoulder = shoulders.mean(axis=0)
        mid_hip = hips.mean(axis=0)

        neck_angle = angle_between(mid_ear - mid_shoulder, self.ideal_vertical)
        spine_angle = angle_between(mid_shoulder - mid_hip, self.ideal_vertical)
        shoulder_diff = shoulders[0] - shoulders[1]
        ear_diff = ears[0] - ears[1]
        shoulder_width = float(np.linalg.norm(shoulders[1] - shoulders[0]))
        ear_distance = float(np.linalg.norm(ears[1] - ears[0]))
        torso_height = float(np.linalg.norm(mid_shoulder - mid_hip))
        face_scale = ear_distance

        head_tilt_score = clamp(1 - abs(nose[2] - mid_ear[2]) * 1.2)
        neck_vertical_score = clamp(1 - abs(neck_angle) / 45.0)
        shoulder_level_score = clamp(1 - abs(shoulder_diff[1]) * 5.0)
        shoulder_roll_score = clamp(1 - abs(shoulder_diff[2]) * 2.0)
        spine_alignment_score = clamp(1 - abs(spine_angle) / 45.0)
        ideal_ear_distance = max(shoulder_width * 0.7, 1e-6)
        head_rotation_score = clamp(1 - abs(ear_distance - ideal_ear_distance) / ideal_ear_distance)
        head_side_tilt_score = clamp(1 - abs(ear_diff[1]) * 5.0)
        distance_score = self.distance_score(face_scale, shoulder_width, torso_height, baseline)

        raw_scores = np.array(
            [
                head_tilt_score,
                neck_vertical_score,
                shoulder_level_score,
                shoulder_roll_score,
                spine_alignment_score,
                head_rotation_score,
                head_side_tilt_score,
            ]
        )
        weighted_score = float(np.clip(np.dot(raw_scores, WEIGHTS) * 100, 0, 100))
        posture_score = min(weighted_score, distance_score)
        visibility = [points[int(x.value), 3] if points.shape[1] > 3 else 1.0 for x in []]
        confidence = 1.0 if not visibility else float(np.mean(visibility))

        return Metrics(
            posture_score=posture_score,
            head_tilt_score=float(head_tilt_score),
            neck_vertical_score=float(neck_vertical_score),
            shoulder_level_score=float(shoulder_level_score),
            shoulder_roll_score=float(shoulder_roll_score),
            spine_alignment_score=float(spine_alignment_score),
            head_rotation_score=float(head_rotation_score),
            head_side_tilt_score=float(head_side_tilt_score),
            neck_angle=float(neck_angle),
            shoulder_vertical_delta=float(abs(shoulder_diff[1])),
            shoulder_roll_delta=float(abs(shoulder_diff[2])),
            spine_angle=float(spine_angle),
            head_side_tilt_delta=float(abs(ear_diff[1])),
            face_scale=float(face_scale),
            shoulder_width=float(shoulder_width),
            torso_height=float(torso_height),
            distance_score=float(distance_score),
            confidence=confidence,
        )

    def distance_score(
        self,
        face_scale: float,
        shoulder_width: float,
        torso_height: float,
        baseline: Optional[dict[str, float]],
    ) -> float:
        absolute_close = max(face_scale - 0.18, shoulder_width - 0.38, torso_height - 0.55)
        absolute_penalty = max(0.0, absolute_close) * 260.0
        relative_penalty = 0.0
        if baseline:
            ratios = []
            for key, current in (
                ("face_scale", face_scale),
                ("shoulder_width", shoulder_width),
                ("torso_height", torso_height),
            ):
                base = float(baseline.get(key, 0.0) or 0.0)
                if base > 1e-6:
                    ratios.append(max(0.0, (current - base) / base))
            if ratios:
                relative_penalty = max(ratios) * 140.0
        return float(np.clip(100.0 - max(absolute_penalty, relative_penalty), 0, 100))

    def primary_issue(self, metrics: Metrics, baseline: Optional[dict[str, float]]) -> str:
        if metrics.distance_score < TOO_CLOSE_SCORE_THRESHOLD:
            return "tooClose"
        if metrics.neck_angle > NECK_FORWARD_DEG:
            return "headForward"
        if metrics.spine_angle > SLOUCHING_SPINE_DEG:
            return "slouching"
        if (
            metrics.shoulder_level_score < SHOULDER_SCORE_THRESHOLD
            or metrics.shoulder_roll_score < SHOULDER_SCORE_THRESHOLD
        ):
            return "shoulderTilt"
        if metrics.head_side_tilt_score < HEAD_TILT_SCORE_THRESHOLD:
            return "headTilt"
        return "unknown"


def open_camera(camera_id: int) -> cv2.VideoCapture:
    cap = cv2.VideoCapture(camera_id, CAMERA_BACKEND)
    if not cap.isOpened() and CAMERA_BACKEND:
        cap.release()
        cap = cv2.VideoCapture(camera_id)
    return cap


def read_baseline(payload: Optional[str]) -> Optional[dict[str, float]]:
    if not payload:
        return None
    decoded = json.loads(payload)
    if "metrics" in decoded:
        return decoded["metrics"]
    return decoded


def emit(payload: dict[str, Any]) -> None:
    print(json.dumps(payload, separators=(",", ":")), flush=True)


def capture_readings(duration: float, camera_id: int, baseline: Optional[dict[str, float]]) -> list[Reading]:
    cap = open_camera(camera_id)
    if not cap.isOpened():
        raise RuntimeError("Unable to open camera")
    scorer = PoseScorer()
    readings: list[Reading] = []
    deadline = time.monotonic() + duration
    try:
        while time.monotonic() < deadline:
            ok, frame = cap.read()
            if not ok:
                time.sleep(0.05)
                continue
            reading = scorer.process(frame, baseline)
            if reading:
                readings.append(reading)
            time.sleep(0.05)
    finally:
        scorer.close()
        cap.release()
    return readings


def aggregate(readings: list[Reading], baseline: Optional[dict[str, float]]) -> Reading:
    if not readings:
        return Reading(
            type="reading",
            status="absent",
            score=100,
            primaryIssue="unknown",
            confidence=0,
            personVisible=False,
            metrics={},
        )
    metric_keys = readings[-1].metrics.keys()
    metrics = {key: float(np.mean([r.metrics.get(key, 0.0) for r in readings])) for key in metric_keys}
    score = int(round(float(np.mean([r.score for r in readings]))))
    issues = [r.primaryIssue for r in readings if r.primaryIssue != "unknown"]
    issue = max(set(issues), key=issues.count) if issues else "unknown"
    status = "good" if score >= 65 and issue == "unknown" else "drifting"
    return Reading(
        type="reading",
        status=status,
        score=score,
        primaryIssue=issue,
        confidence=float(np.mean([r.confidence for r in readings])),
        personVisible=True,
        metrics=metrics,
    )


def command_calibrate(args: argparse.Namespace) -> None:
    readings = capture_readings(args.duration, args.camera, None)
    reading = aggregate(readings, None)
    if not reading.personVisible:
        emit({"type": "error", "code": "no_person", "message": "No posture landmarks captured"})
        sys.exit(2)
    emit({"type": "calibration", "metrics": reading.metrics, "score": reading.score})


def command_sample(args: argparse.Namespace) -> None:
    baseline = read_baseline(args.baseline)
    readings = capture_readings(args.duration, args.camera, baseline)
    emit(asdict(aggregate(readings, baseline)))


def command_stream(args: argparse.Namespace) -> None:
    baseline = read_baseline(args.baseline)
    cap = open_camera(args.camera)
    if not cap.isOpened():
        emit({"type": "error", "code": "camera_unavailable", "message": "Unable to open camera"})
        sys.exit(3)
    scorer = PoseScorer()
    window: list[Reading] = []
    frame_delay = 1.0 / max(args.fps, 1)
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                time.sleep(0.05)
                continue
            reading = scorer.process(frame, baseline)
            if reading:
                window.append(reading)
                window = window[-max(args.window, 1) :]
                emit(asdict(aggregate(window, baseline)))
            else:
                emit(asdict(aggregate([], baseline)))
            time.sleep(frame_delay)
    finally:
        scorer.close()
        cap.release()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--camera", type=int, default=0)
    subparsers = parser.add_subparsers(dest="command", required=True)

    calibrate = subparsers.add_parser("calibrate")
    calibrate.add_argument("--duration", type=float, default=8.0)
    calibrate.set_defaults(func=command_calibrate)

    sample = subparsers.add_parser("sample")
    sample.add_argument("--duration", type=float, default=3.0)
    sample.add_argument("--baseline", type=str)
    sample.set_defaults(func=command_sample)

    stream = subparsers.add_parser("stream")
    stream.add_argument("--baseline", type=str)
    stream.add_argument("--fps", type=int, default=5)
    stream.add_argument("--window", type=int, default=10)
    stream.set_defaults(func=command_stream)

    args = parser.parse_args()
    try:
        args.func(args)
    except Exception as exc:
        emit({"type": "error", "code": "runtime_error", "message": str(exc)})
        sys.exit(1)


if __name__ == "__main__":
    main()
