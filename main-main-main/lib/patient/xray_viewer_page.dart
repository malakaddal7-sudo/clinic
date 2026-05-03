import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gallery_saver/gallery_saver.dart';

class XRayViewerPage extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;

  const XRayViewerPage({super.key, required this.urls, this.initialIndex = 0});

  @override
  State<XRayViewerPage> createState() => _XRayViewerPageState();
}

class _XRayViewerPageState extends State<XRayViewerPage> {
  late PageController _pageController;
  late int _currentIndex;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _downloadCurrentImage() async {
    if (_isDownloading) return;

    setState(() => _isDownloading = true);

    try {
      var status = await Permission.storage.request();
      if (!status.isGranted) {
        status = await Permission.photos.request();
        if (!status.isGranted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Permission denied'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
      }

      final url = widget.urls[_currentIndex];
      final dir = await getTemporaryDirectory();
      final filePath =
          '${dir.path}/xray_${_currentIndex}_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final dio = Dio();
      await dio.download(url, filePath);

      final result = await GallerySaver.saveImage(
        filePath,
        albumName: 'DocLine X-Ray',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result == true
                  ? 'X-Ray ${_currentIndex + 1} saved to gallery!'
                  : 'Failed to save image',
            ),
            backgroundColor: result == true
                ? const Color(0xFF00897B)
                : Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloading = false);
      }
    }
  }

  Future<void> _downloadAllImages() async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);

    int successCount = 0;

    try {
      var status = await Permission.storage.request();
      if (!status.isGranted) status = await Permission.photos.request();
      if (!status.isGranted) {
        setState(() => _isDownloading = false);
        return;
      }

      for (int i = 0; i < widget.urls.length; i++) {
        try {
          final dir = await getTemporaryDirectory();
          final filePath =
              '${dir.path}/xray_${i}_${DateTime.now().millisecondsSinceEpoch}.jpg';
          final dio = Dio();
          await dio.download(widget.urls[i], filePath);
          final result = await GallerySaver.saveImage(
            filePath,
            albumName: 'DocLine X-Ray',
          );
          if (result == true) successCount++;
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$successCount/${widget.urls.length} X-Rays saved to gallery!',
            ),
            backgroundColor: const Color(0xFF00897B),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'X-Ray ${_currentIndex + 1} / ${widget.urls.length}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          // Download current
          if (_isDownloading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF00897B),
                ),
              ),
            )
          else ...[
            IconButton(
              icon: const Icon(Icons.download_rounded, color: Colors.white),
              tooltip: 'Download this X-Ray',
              onPressed: _downloadCurrentImage,
            ),
            if (widget.urls.length > 1)
              IconButton(
                icon: const Icon(
                  Icons.download_for_offline_rounded,
                  color: Colors.white,
                ),
                tooltip: 'Download all X-Rays',
                onPressed: _downloadAllImages,
              ),
          ],
        ],
      ),
      body: Stack(
        children: [
          // Zoomable PageView
          PageView.builder(
            controller: _pageController,
            itemCount: widget.urls.length,
            onPageChanged: (i) => setState(() => _currentIndex = i),
            itemBuilder: (_, i) => InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: widget.urls[i],
                  fit: BoxFit.contain,
                  placeholder: (_, __) => const Center(
                    child: CircularProgressIndicator(color: Color(0xFF00897B)),
                  ),
                  errorWidget: (_, __, ___) => const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.broken_image_rounded,
                        color: Colors.grey,
                        size: 48,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Failed to load image',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Page indicator dots
          if (widget.urls.length > 1)
            Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  widget.urls.length,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _currentIndex ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: i == _currentIndex
                          ? const Color(0xFF00897B)
                          : Colors.white.withOpacity(0.4),
                    ),
                  ),
                ),
              ),
            ),

          // Swipe hint on first load
          if (widget.urls.length > 1)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Swipe to navigate • Pinch to zoom',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
