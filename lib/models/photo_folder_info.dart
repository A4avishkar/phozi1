/// Model representing a photo folder/album with metadata
class PhotoFolderInfo {
  final String id;
  final String name;
  final int photoCount;
  
  PhotoFolderInfo({
    required this.id,
    required this.name,
    required this.photoCount,
  });
}
