import 'package:flutter_test/flutter_test.dart';
import 'package:phozi/drive_screen.dart';

void main() {
  group('DriveFile Tests', () {
    test('DriveFile creates from JSON without null errors', () {
      final json = {
        'id': 'test_id',
        'name': 'test_file.txt',
        'mimeType': 'text/plain',
        'size': 1024,
        'ownedByMe': true,
      };

      final driveFile = DriveFile.fromJson(json, 'test@example.com');
      
      expect(driveFile.id, 'test_id');
      expect(driveFile.name, 'test_file.txt');
      expect(driveFile.size, 1024);
      expect(driveFile.ownedByMe, true);
      expect(driveFile.accountEmail, 'test@example.com');
    });

    test('DriveFile hash does not crash with valid size', () {
      final driveFile = DriveFile(
        id: 'test_id',
        name: 'test_file.txt',
        mimeType: 'text/plain',
        size: 1024,
        accountEmail: 'test@example.com',
      );
      
      expect(driveFile.hash, isNotEmpty);
    });
  });
}
