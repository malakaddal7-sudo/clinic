import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_gallery_saver/image_gallery_saver.dart';
import '../patient/xray_viewer_page.dart';

class XRayViewWidget extends StatelessWidget {
  final String appointmentId;

  const XRayViewWidget({super.key, required this.appointmentId});

  Future<void> _downloadImage(
    BuildContext context,
    String url,
    int index,
  ) async {
    try {
      var status = await Permission.storage.request();
      if (!status.isGranted) {
        status = await Permission.photos.request();
        if (!status.isGranted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Storage permission denied'),
              backgroundColor: Colors.red,
            ),
          );
          return;
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: 12),
              Text('Downloading X-Ray...'),
            ],
          ),
          duration: Duration(seconds: 10),
          backgroundColor: Color(0xFF00897B),
        ),
      );

      final dir = await getTemporaryDirectory();
      final filePath = '${dir.path}/xray_${appointmentId}_$index.jpg';

      final dio = Dio();
      await dio.download(url, filePath);

      final result = await ImageGallerySaver.saveFile(filePath);

      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      final success = result['isSuccess'] == true;
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('X-Ray saved to gallery successfully!'),
            backgroundColor: Color(0xFF00897B),
            duration: Duration(seconds: 3),
          ),
        );
      } else {
        throw Exception('Failed to save to gallery');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Download failed: ${e.toString()}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('appointments')
          .doc(appointmentId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const SizedBox(
            height: 60,
            child: Center(
              child: Text(
                'Error loading X-Ray data',
                style: TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
          );
        }

        final data = snapshot.data?.data() as Map<String, dynamic>?;
        final urls = List<String>.from(data?['xrayUrls'] ?? []);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00897B).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.image_search_rounded,
                    color: Color(0xFF00897B),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  urls.isEmpty ? 'X-Ray' : 'X-Ray (${urls.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF004D40),
                  ),
                ),
                if (urls.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00897B),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'From Doctor',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),

            const SizedBox(height: 10),

            if (snapshot.connectionState == ConnectionState.waiting)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFB2DFDB)),
                ),
                child: const Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF00897B),
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Loading X-Ray images...',
                        style: TextStyle(
                          color: Color(0xFF00897B),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (urls.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFB2DFDB)),
                ),
                child: const Center(
                  child: Text(
                    'No X-Ray from doctor yet',
                    style: TextStyle(color: Color(0xFF00897B), fontSize: 12),
                  ),
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 130,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: urls.length,
                      itemBuilder: (_, i) => _XRayThumbnail(
                        url: urls[i],
                        index: i,
                        allUrls: urls,
                        onDownload: () => _downloadImage(context, urls[i], i),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (urls.length > 1)
                    GestureDetector(
                      onTap: () async {
                        for (int i = 0; i < urls.length; i++) {
                          await _downloadImage(context, urls[i], i);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00897B).withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFF00897B).withOpacity(0.3),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.download_rounded,
                              color: Color(0xFF00897B),
                              size: 14,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Download All X-Rays',
                              style: TextStyle(
                                color: Color(0xFF00897B),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _XRayThumbnail extends StatelessWidget {
  final String url;
  final int index;
  final List<String> allUrls;
  final VoidCallback onDownload;

  const _XRayThumbnail({
    required this.url,
    required this.index,
    required this.allUrls,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 10),
      width: 120,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF00897B), width: 1.5),
      ),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              placeholder: (_, __) => const Center(
                child: CircularProgressIndicator(
                  color: Color(0xFF00897B),
                  strokeWidth: 2,
                ),
              ),
              errorWidget: (_, __, ___) => const Center(
                child: Icon(Icons.broken_image_rounded, color: Colors.grey),
              ),
            ),
          ),
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      XRayViewerPage(urls: allUrls, initialIndex: index),
                ),
              ),
              child: Container(color: Colors.transparent),
            ),
          ),
          Positioned(
            bottom: 28,
            right: 4,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.zoom_out_map_rounded,
                color: Colors.white,
                size: 12,
              ),
            ),
          ),
          Positioned(
            bottom: 4,
            right: 4,
            child: GestureDetector(
              onTap: onDownload,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF00897B).withOpacity(0.9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.download_rounded,
                  color: Colors.white,
                  size: 12,
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.5),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
