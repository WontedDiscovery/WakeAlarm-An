import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';

// 手機目前的方向（度數），用來補償 Android 鏡頭感光元件的旋轉
const _deviceDegrees = {
  DeviceOrientation.portraitUp: 0,
  DeviceOrientation.landscapeLeft: 90,
  DeviceOrientation.portraitDown: 180,
  DeviceOrientation.landscapeRight: 270,
};

/// 把相機影格轉成 ML Kit 能讀的 InputImage。
/// Android 需要依手機方向補償旋轉，而且要確保送進去的是「沒有補白」的 NV21。
InputImage? cameraImageToInput(CameraImage img, CameraController c) {
  final cam = c.description;
  final sensor = cam.sensorOrientation;
  final size = Size(img.width.toDouble(), img.height.toDouble());

  if (Platform.isIOS) {
    final rotation = InputImageRotationValue.fromRawValue(sensor);
    if (rotation == null || img.planes.isEmpty) return null;
    final plane = img.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: size,
        rotation: rotation,
        format: InputImageFormat.bgra8888,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  // Android：前鏡頭 = 感光元件 + 手機方向；後鏡頭 = 感光元件 - 手機方向
  final dev = _deviceDegrees[c.value.deviceOrientation] ?? 0;
  final comp = cam.lensDirection == CameraLensDirection.front
      ? (sensor + dev) % 360
      : (sensor - dev + 360) % 360;
  final rotation = InputImageRotationValue.fromRawValue(comp);
  if (rotation == null) return null;

  final bytes = img.planes.length == 1 ? _packedNv21(img) : _yuv420ToNv21(img);
  if (bytes == null) return null;
  return InputImage.fromBytes(
    bytes: bytes,
    metadata: InputImageMetadata(
      size: size,
      rotation: rotation,
      format: InputImageFormat.nv21,
      bytesPerRow: img.width,
    ),
  );
}

// 單一平面的 NV21：如果每列後面有補白（bytesPerRow > 寬度），要先去掉，
// 因為 Android 版 ML Kit 不看 bytesPerRow，補白會讓整張圖歪掉
Uint8List? _packedNv21(CameraImage img) {
  final p = img.planes.first;
  final w = img.width, h = img.height, stride = p.bytesPerRow;
  if (stride <= w) return p.bytes;
  final rows = h + h ~/ 2;
  if (p.bytes.length < stride * (rows - 1) + w) return null;
  final out = Uint8List(w * rows);
  for (var r = 0; r < rows; r++) {
    out.setRange(r * w, r * w + w, p.bytes, r * stride);
  }
  return out;
}

// 三個平面的 YUV_420_888 轉成 NV21（Y 全部，接著 V、U 交錯）
Uint8List? _yuv420ToNv21(CameraImage img) {
  if (img.planes.length < 3) return null;
  final w = img.width, h = img.height;
  final yP = img.planes[0], uP = img.planes[1], vP = img.planes[2];
  final cw = w ~/ 2, ch = h ~/ 2;
  final out = Uint8List(w * h + cw * ch * 2);
  var i = 0;
  for (var r = 0; r < h; r++) {
    out.setRange(i, i + w, yP.bytes, r * yP.bytesPerRow);
    i += w;
  }
  final uStep = uP.bytesPerPixel ?? 1, vStep = vP.bytesPerPixel ?? 1;
  for (var r = 0; r < ch; r++) {
    for (var col = 0; col < cw; col++) {
      out[i++] = vP.bytes[r * vP.bytesPerRow + col * vStep];
      out[i++] = uP.bytes[r * uP.bytesPerRow + col * uStep];
    }
  }
  return out;
}
