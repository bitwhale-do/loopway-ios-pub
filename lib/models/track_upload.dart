import 'track_point.dart';

/// POST /api/tracks 请求体，对齐 openapi.yaml 的 TrackUploadRequest。
class TrackUploadRequest {
  const TrackUploadRequest({
    required this.runId,
    required this.lastSeq,
    required this.points,
  });

  final String runId;

  /// 客户端已知服务端接收的最大 seq；0 表示首次上传。
  final int lastSeq;

  /// 单次最多 2000 点（契约 maxItems）。
  final List<TrackPoint> points;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'run_id': runId,
        'last_seq': lastSeq,
        'points': points.map((p) => p.toJson()).toList(growable: false),
      };
}

/// POST /api/tracks 响应体，对齐 TrackUploadResponse。
class TrackUploadResponse {
  const TrackUploadResponse({
    required this.runId,
    required this.lastSeq,
    required this.accepted,
    required this.duplicated,
  });

  final String runId;
  final int lastSeq;
  final int accepted;
  final int duplicated;

  factory TrackUploadResponse.fromJson(Map<String, dynamic> json) {
    return TrackUploadResponse(
      runId: json['run_id'] as String,
      lastSeq: (json['last_seq'] as num).toInt(),
      accepted: (json['accepted'] as num).toInt(),
      duplicated: (json['duplicated'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'run_id': runId,
        'last_seq': lastSeq,
        'accepted': accepted,
        'duplicated': duplicated,
      };
}
