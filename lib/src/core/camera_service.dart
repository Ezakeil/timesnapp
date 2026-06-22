import 'package:camera/camera.dart';

class CameraService {
  List<CameraDescription> _cameras = [];
  CameraController? controller;

  Future<void> initialize() async {
    _cameras = await availableCameras();
    if (_cameras.isEmpty) return;
    controller = CameraController(_cameras[0], ResolutionPreset.max, enableAudio: false);
    await controller!.initialize();
  }

  bool get isInitialized => controller?.value.isInitialized ?? false;

  Future<void> dispose() async {
    await controller?.dispose();
    controller = null;
  }

  Future<void> switchCamera() async {
    if (_cameras.length < 2) return;
    final current = controller?.description;
    final idx = _cameras.indexWhere((c) => c.name == current?.name && c.lensDirection == current?.lensDirection);
    final next = _cameras[(idx + 1) % _cameras.length];
    await controller?.dispose();
    controller = CameraController(next, ResolutionPreset.max, enableAudio: false);
    await controller!.initialize();
  }

  Future<XFile?> takePicture() async {
    if (!isInitialized) return null;
    if (controller!.value.isTakingPicture) return null;
    return await controller!.takePicture();
  }
}
