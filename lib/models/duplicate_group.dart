import 'photo_item.dart';

// Minimal duplicate group
class DuplicateGroup {
  final String hash;
  final List<PhotoItem> photos;
  final List<String> accountEmails;
  const DuplicateGroup({required this.hash, required this.photos, this.accountEmails = const []});
}
