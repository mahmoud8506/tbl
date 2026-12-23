import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme.dart';

/// Reads a student's QR code so the teacher can check them in without typing.
///
/// The code a student's app shows is `TBL:<attendance code>:<student number>`.
/// The page hands the raw text back to the caller, which does the checking in.
class ScanCheckInPage extends StatefulWidget {
  const ScanCheckInPage({super.key});

  @override
  State<ScanCheckInPage> createState() => _ScanCheckInPageState();
}

class _ScanCheckInPageState extends State<ScanCheckInPage> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  bool _cameraFailed = false;
  String? _problem;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = (barcode.rawValue ?? '').trim();
      if (value.isEmpty) continue;
      if (!value.toUpperCase().startsWith('TBL:')) continue;
      _handled = true;
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E0C22),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0C22),
        elevation: 0,
        foregroundColor: Colors.white,
        title: const Text('Scan a student code', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: 'Torch',
            onPressed: () => _controller.toggleTorch(),
            icon: const Icon(Icons.flashlight_on_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) {
                    if (!_cameraFailed) {
                      // The frame is meaningless without a picture behind it.
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() => _cameraFailed = true);
                      });
                    }
                    // A phone with no usable camera must not be a dead end: the
                    // teacher still has the typed code and the checklist.
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 34),
                            const SizedBox(height: 12),
                            const Text('The camera did not open on this device.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Text('${error.errorCode.name}. Check the app is allowed to use the camera, or check students in from the list.',
                                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                // The frame the teacher lines the code up in.
                if (!_cameraFailed)
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          border: Border.all(color: T.indigo.withValues(alpha: 0.9), width: 3),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: const Color(0xFF0E0C22),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Point the camera at the QR code on the student\'s screen. Each code checks in one student.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.4),
                ),
                if (_problem != null) ...[
                  const SizedBox(height: 8),
                  Text(_problem!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 12)),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.transparent,
                    side: const BorderSide(color: Colors.white30),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.keyboard_outlined, size: 17),
                  label: const Text('Check in from the list instead'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
