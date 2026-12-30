import 'dart:io';
import 'dart:ui';

import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ExportException implements Exception {
  const ExportException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Hands downloaded recordings to the phone.
class PhoneExport {
  const PhoneExport();

  /// An empty folder for the next download.
  Future<Directory> workspace(String folder) async {
    final root = Directory(
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}exports',
    );
    if (await root.exists()) await root.delete(recursive: true);
    return Directory('${root.path}${Platform.pathSeparator}$folder')
        .create(recursive: true);
  }

  /// Opens the share sheet, where the files can be saved to Files.
  Future<void> saveFiles(List<File> files, {Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final file in files) XFile(file.path)],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> saveVideo(File video) async {
    try {
      if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
        throw const ExportException(
          'Allow CrowFeed to add to Photos in your phone settings.',
        );
      }
      await Gal.putVideo(video.path);
    } on GalException catch (error) {
      throw ExportException(
        error.type == GalExceptionType.permissionDenied
            ? 'Allow CrowFeed to add to Photos in your phone settings.'
            : "Couldn't save the video to Photos.",
      );
    }
  }
}
