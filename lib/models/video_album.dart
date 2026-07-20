class VideoAlbum {
  final String id; // AssetPathEntity id
  final String name;
  final int count;
  final String? coverAssetId;

  const VideoAlbum({
    required this.id,
    required this.name,
    required this.count,
    this.coverAssetId,
  });
}


