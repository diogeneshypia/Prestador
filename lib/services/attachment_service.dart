import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_models.dart';
import '../repositories/app_repository.dart';

class AttachmentService {
  AttachmentService(this.repository);

  final AppRepository repository;
  final _picker = ImagePicker();

  Future<Attachment?> pickImage({
    required String parentType,
    required String parentId,
    required bool fromCamera,
  }) async {
    final picked = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return null;
    return _copyAndSave(
      sourcePath: picked.path,
      parentType: parentType,
      parentId: parentId,
      mimeType: 'image/${p.extension(picked.path).replaceFirst('.', '')}',
    );
  }

  Future<Attachment?> pickFile({
    required String parentType,
    required String parentId,
  }) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return _copyAndSave(
      sourcePath: path,
      parentType: parentType,
      parentId: parentId,
      mimeType: p.extension(path).toLowerCase() == '.pdf'
          ? 'application/pdf'
          : 'image/${p.extension(path).replaceFirst('.', '')}',
    );
  }

  Future<String?> pickStandaloneFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    return result?.files.single.path;
  }

  Future<String> copyStandaloneFile(String sourcePath, String folder) async {
    final directory = await _attachmentsDirectory(folder);
    final safeName =
        '${DateTime.now().millisecondsSinceEpoch}_${p.basename(sourcePath)}';
    final target = File(p.join(directory.path, safeName));
    return File(sourcePath).copy(target.path).then((file) => file.path);
  }

  Future<void> open(String path) async {
    await OpenFilex.open(path);
  }

  Future<Attachment> _copyAndSave({
    required String sourcePath,
    required String parentType,
    required String parentId,
    required String mimeType,
  }) async {
    final directory = await _attachmentsDirectory(parentType);
    final fileName =
        '${DateTime.now().millisecondsSinceEpoch}_${p.basename(sourcePath)}';
    final targetPath = p.join(directory.path, fileName);
    await File(sourcePath).copy(targetPath);
    final attachment = Attachment(
      id: repository.newId(),
      parentType: parentType,
      parentId: parentId,
      fileName: p.basename(targetPath),
      path: targetPath,
      mimeType: mimeType,
      createdAt: DateTime.now(),
    );
    await repository.saveAttachment(attachment);
    return attachment;
  }

  Future<Directory> _attachmentsDirectory(String parentType) async {
    final directory = await getApplicationDocumentsDirectory();
    final attachments = Directory(
      p.join(directory.path, 'attachments', parentType),
    );
    await attachments.create(recursive: true);
    return attachments;
  }
}
