import 'package:photo_manager/photo_manager.dart';
import 'permission_handler.dart';

class PhotoService {
  static Future<List<AssetEntity>> getPhotos() async {
    final granted = await PermissionService.requestPhotoPermission();
    if (granted) {
      final albums = await PhotoManager.getAssetPathList(type: RequestType.image);
      if (albums.isNotEmpty) {
        final recentAlbum = albums.first;
        final photos = await recentAlbum.getAssetListRange(start: 0, end: 1000);
        return photos;
      }
    }
    return [];
  }
} 