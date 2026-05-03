import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AddDiagnosisPage extends StatefulWidget {
  final String appointmentId;
  final String patientId;
  final String patientName;

  const AddDiagnosisPage({
    super.key,
    required this.appointmentId,
    required this.patientId,
    required this.patientName,
  });

  @override
  State<AddDiagnosisPage> createState() => _AddDiagnosisPageState();
}

class _AddDiagnosisPageState extends State<AddDiagnosisPage> {
  final _diagnosisCtrl = TextEditingController();
  final _treatmentCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  List<File> _selectedImages = [];
  List<String> _existingXrayUrls = [];
  bool _isLoading = false;
  bool _isSaving = false;

  final _picker = ImagePicker();
  final _storage = FirebaseStorage.instance;
  final _firestore = FirebaseFirestore.instance;

  @override
  void initState() {
    super.initState();
    _loadExistingData();
  }

  @override
  void dispose() {
    _diagnosisCtrl.dispose();
    _treatmentCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingData() async {
    setState(() => _isLoading = true);
    try {
      final doc = await _firestore
          .collection('appointments')
          .doc(widget.appointmentId)
          .get();

      if (doc.exists && mounted) {
        final data = doc.data()!;
        _diagnosisCtrl.text = data['diagnosis'] ?? '';
        _treatmentCtrl.text = data['treatment'] ?? '';
        _notesCtrl.text = data['notes'] ?? '';
        _existingXrayUrls = List<String>.from(data['xrayUrls'] ?? []);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading data: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickImages() async {
    try {
      final picked = await _picker.pickMultiImage(
        imageQuality: 80,
        maxWidth: 1920,
        maxHeight: 1920,
      );

      if (picked.isNotEmpty && mounted) {
        setState(() {
          _selectedImages.addAll(picked.map((xf) => File(xf.path)));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error picking images: $e')));
      }
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );

      if (picked != null && mounted) {
        setState(() {
          _selectedImages.add(File(picked.path));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Camera error: $e')));
      }
    }
  }

  Future<List<String>> _uploadXrays() async {
    final List<String> uploadedUrls = [];
    final doctorId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown';

    for (int i = 0; i < _selectedImages.length; i++) {
      final file = _selectedImages[i];
      final fileName =
          'xrays/${widget.appointmentId}/${doctorId}_${DateTime.now().millisecondsSinceEpoch}_$i.jpg';

      final ref = _storage.ref().child(fileName);
      final uploadTask = await ref.putFile(
        file,
        SettableMetadata(contentType: 'image/jpeg'),
      );

      final url = await uploadTask.ref.getDownloadURL();
      uploadedUrls.add(url);
    }

    return uploadedUrls;
  }

  Future<void> _removeExistingXray(int index) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove X-Ray?'),
        content: const Text('This X-Ray will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _existingXrayUrls.removeAt(index);
      });
    }
  }

  Future<void> _saveDiagnosis() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isSaving) return;

    setState(() => _isSaving = true);

    try {
      // Upload new X-rays
      List<String> newUrls = [];
      if (_selectedImages.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 12),
                Text('Uploading X-Ray images...'),
              ],
            ),
            duration: Duration(seconds: 30),
            backgroundColor: Color(0xFF00897B),
          ),
        );
        newUrls = await _uploadXrays();
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }

      final allXrayUrls = [..._existingXrayUrls, ...newUrls];
      final doctorId = FirebaseAuth.instance.currentUser?.uid ?? '';

      // Fetch doctor name
      final doctorDoc = await _firestore
          .collection('users')
          .doc(doctorId)
          .get();
      final doctorName = doctorDoc.data()?['name'] ?? 'Doctor';

      // Update appointment document
      await _firestore
          .collection('appointments')
          .doc(widget.appointmentId)
          .update({
            'diagnosis': _diagnosisCtrl.text.trim(),
            'treatment': _treatmentCtrl.text.trim(),
            'notes': _notesCtrl.text.trim(),
            'xrayUrls': allXrayUrls,
            'doctorId': doctorId,
            'doctorName': doctorName,
            'diagnosisUpdatedAt': FieldValue.serverTimestamp(),
            'hasDiagnosis': true,
          });

      // Send notification to patient
      await _firestore.collection('notifications').add({
        'userId': widget.patientId,
        'title': 'Medical Record Updated',
        'body': 'Dr. $doctorName added/updated your diagnosis and treatment.',
        'type': 'record_updated',
        'appointmentId': widget.appointmentId,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Diagnosis saved and patient notified!'),
            backgroundColor: Color(0xFF00897B),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0FAF7),
      appBar: AppBar(
        backgroundColor: const Color(0xFF00897B),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Diagnosis',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            Text(
              widget.patientName,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          TextButton.icon(
            onPressed: _isSaving ? null : _saveDiagnosis,
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save_rounded, color: Colors.white, size: 18),
            label: const Text('Save', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF00897B)),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Diagnosis field
                  _buildSection(
                    icon: Icons.search_rounded,
                    title: 'Diagnosis',
                    child: TextFormField(
                      controller: _diagnosisCtrl,
                      maxLines: 3,
                      decoration: _inputDecoration(
                        'Enter diagnosis details...',
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true)
                          ? 'Diagnosis is required'
                          : null,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Treatment field
                  _buildSection(
                    icon: Icons.healing_rounded,
                    title: 'Treatment Plan',
                    child: TextFormField(
                      controller: _treatmentCtrl,
                      maxLines: 3,
                      decoration: _inputDecoration('Enter treatment plan...'),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Notes field
                  _buildSection(
                    icon: Icons.notes_rounded,
                    title: 'Additional Notes',
                    child: TextFormField(
                      controller: _notesCtrl,
                      maxLines: 3,
                      decoration: _inputDecoration('Any additional notes...'),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // X-Ray section
                  _buildSection(
                    icon: Icons.image_rounded,
                    title: 'X-Ray Images',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Existing X-Rays
                        if (_existingXrayUrls.isNotEmpty) ...[
                          const Text(
                            'Existing X-Rays:',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 90,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: _existingXrayUrls.length,
                              itemBuilder: (_, i) => Stack(
                                children: [
                                  Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    width: 80,
                                    height: 80,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFF00897B),
                                      ),
                                      image: DecorationImage(
                                        image: NetworkImage(
                                          _existingXrayUrls[i],
                                        ),
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 8,
                                    child: GestureDetector(
                                      onTap: () => _removeExistingXray(i),
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: const BoxDecoration(
                                          color: Colors.red,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          color: Colors.white,
                                          size: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // New selected images
                        if (_selectedImages.isNotEmpty) ...[
                          const Text(
                            'New X-Rays to upload:',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 90,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: _selectedImages.length,
                              itemBuilder: (_, i) => Stack(
                                children: [
                                  Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    width: 80,
                                    height: 80,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: Colors.orange,
                                        width: 2,
                                      ),
                                      image: DecorationImage(
                                        image: FileImage(_selectedImages[i]),
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 8,
                                    child: GestureDetector(
                                      onTap: () => setState(
                                        () => _selectedImages.removeAt(i),
                                      ),
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: const BoxDecoration(
                                          color: Colors.red,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          color: Colors.white,
                                          size: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 4,
                                    left: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.orange.withOpacity(0.8),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'New',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Add image buttons
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickImages,
                                icon: const Icon(
                                  Icons.photo_library_rounded,
                                  size: 16,
                                ),
                                label: const Text('Gallery'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF00897B),
                                  side: const BorderSide(
                                    color: Color(0xFF00897B),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickFromCamera,
                                icon: const Icon(
                                  Icons.camera_alt_rounded,
                                  size: 16,
                                ),
                                label: const Text('Camera'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF00897B),
                                  side: const BorderSide(
                                    color: Color(0xFF00897B),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        if (_selectedImages.isNotEmpty ||
                            _existingXrayUrls.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '${_existingXrayUrls.length + _selectedImages.length} image(s) total',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF00897B),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Save button
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveDiagnosis,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_rounded),
                      label: Text(_isSaving ? 'Saving...' : 'Save Diagnosis'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00897B),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildSection({
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFB2DFDB)),
      ),
      child: Column(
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
                child: Icon(icon, color: const Color(0xFF00897B), size: 16),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: Color(0xFF004D40),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
      filled: true,
      fillColor: const Color(0xFFF0FAF7),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFB2DFDB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFB2DFDB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF00897B), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Colors.red),
      ),
      contentPadding: const EdgeInsets.all(12),
    );
  }
}
