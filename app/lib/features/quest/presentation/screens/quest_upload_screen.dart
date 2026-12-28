import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import '../../../quest/application/providers/quest_provider.dart';

/// Quest upload screen - upload files and start quest
class QuestUploadScreen extends ConsumerStatefulWidget {
  const QuestUploadScreen({super.key, this.forImage = false});

  /// Opened from "Ask Image": picks pictures only and says so, instead of
  /// presenting the general quest form.
  final bool forImage;

  @override
  ConsumerState<QuestUploadScreen> createState() => _QuestUploadScreenState();
}

class _QuestUploadScreenState extends ConsumerState<QuestUploadScreen> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  List<PlatformFile> _selectedFiles = [];
  bool _isLoading = false;

  bool get _canCreate =>
      !_isLoading &&
      _titleController.text.trim().isNotEmpty &&
      (!widget.forImage || _selectedFiles.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _titleController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        // ignore: deprecated_member_use
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: widget.forImage
            ? const ['jpg', 'jpeg', 'png']
            : const [
                'pdf',
                'jpg',
                'jpeg',
                'png',
                'txt',
                'doc',
                'docx',
                'mp3',
                'wav',
                'm4a',
                'aac',
              ],
      );

      if (files.isNotEmpty) {
        setState(() {
          _selectedFiles = files;
        });
        // Asking about a picture should not need a name typed first.
        if (widget.forImage && _titleController.text.trim().isEmpty) {
          _titleController.text = files.first.name;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error picking files: $e')));
      }
    }
  }

  Future<void> _createQuest() async {
    if (_titleController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a quest title')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Create quest
      final quest = await ref.read(
        createQuestProvider(_titleController.text).future,
      );

      // Upload files if selected
      for (final file in _selectedFiles) {
        if (file.path != null) {
          await ref.read(uploadFileProvider((quest.id, file.path!)).future);
        }
      }

      if (mounted) {
        // Navigate to quest chat screen
        context.go('/quest/${quest.id}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error creating quest: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final forImage = widget.forImage;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(forImage ? 'Ask Image' : 'New Quest'),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title section
                Text(
                  forImage ? 'Ask about a picture' : 'Create a New Quest',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  forImage
                      ? 'Airo reads the text and objects in it on this device.'
                      : 'Upload files and ask AI questions about them',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.grey),
                ),
                const SizedBox(height: 24),

                if (!forImage) ...[
                  // Quest title input
                  TextField(
                    controller: _titleController,
                    decoration: InputDecoration(
                      labelText: 'Quest Title',
                      hintText: 'e.g., Diet Plan Analysis',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      prefixIcon: const Icon(Icons.title),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Description input
                  TextField(
                    controller: _descriptionController,
                    decoration: InputDecoration(
                      labelText: 'Description (Optional)',
                      hintText: 'What do you want to accomplish?',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      prefixIcon: const Icon(Icons.description),
                    ),
                    maxLines: 3,
                  ),
                  const SizedBox(height: 24),
                ],

                // File upload section
                Text(
                  forImage ? 'Picture' : 'Upload Files',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),

                // File upload button
                ElevatedButton.icon(
                  onPressed: _isLoading ? null : _pickFiles,
                  icon: Icon(
                    forImage ? Icons.image_outlined : Icons.upload_file,
                  ),
                  label: Text(forImage ? 'Choose picture' : 'Select Files'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 16,
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Selected files list
                if (_selectedFiles.isNotEmpty)
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Selected Files (${_selectedFiles.length})',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          ...List.generate(_selectedFiles.length, (index) {
                            final file = _selectedFiles[index];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  const Icon(Icons.insert_drive_file, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          file.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 20),
                                    onPressed: () {
                                      setState(() {
                                        _selectedFiles.removeAt(index);
                                      });
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                if (_selectedFiles.isEmpty && !forImage)
                  Text(
                    'Files are optional. You can create a quest now and add context later.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.62),
                    ),
                  ),
                const SizedBox(height: 32),

                // Create button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _canCreate ? _createQuest : null,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(forImage ? 'Ask about it' : 'Create Quest'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
