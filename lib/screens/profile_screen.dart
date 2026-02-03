import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _editing = false;
  bool _uploading = false;
  late TextEditingController _nameController;
  late TextEditingController _numberController;
  late TextEditingController _ageController;
  String? _selectedGender;
  String? _selectedRole;
  final List<String> _genders = ['Male', 'Female', 'Other'];
  final List<String> _roles = ['Guardian', 'Ward'];

  Widget _buildWelcomeMessage(user) {
    String role = user.role ?? '';
    String name = user.name ?? '';
    String displayRole =
        role.isNotEmpty ? role[0].toUpperCase() + role.substring(1) : '';
    String message = name.isNotEmpty
        ? 'Welcome, $name${displayRole.isNotEmpty ? ' ($displayRole)' : ''}!'
        : 'Welcome!';
    return Text(
      message,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.blue[900],
            fontWeight: FontWeight.w600,
          ),
      textAlign: TextAlign.center,
    );
  }

  Widget _profileDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('$label:', style: const TextStyle(fontWeight: FontWeight.w600)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w400),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _numberController = TextEditingController();
    _ageController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _numberController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage(String userId) async {
    setState(() => _uploading = true);
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      final ref =
          FirebaseStorage.instance.ref().child('profile_images/$userId.jpg');
      await ref.putData(await pickedFile.readAsBytes());
      final url = await ref.getDownloadURL();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .update({'profileImageUrl': url});
    }
    setState(() => _uploading = false);
  }

  Future<void> _saveProfile(String userId) async {
    await FirebaseFirestore.instance.collection('users').doc(userId).update({
      'name': _nameController.text,
      'number': _numberController.text,
      'gender': _selectedGender,
      'age': int.tryParse(_ageController.text),
      'role': _selectedRole,
    });
    // Reload user data and update provider
    final updatedDoc =
        await FirebaseFirestore.instance.collection('users').doc(userId).get();
    if (updatedDoc.exists) {
      final updatedUser = updatedDoc.data();
      if (updatedUser != null) {
        // Update AuthProvider's currentUser
        final authProvider = context.read<AuthProvider>();
        final current = authProvider.currentUser;
        if (current != null) {
          authProvider.currentUser = current.copyWith(
            name: updatedUser['name'] ?? current.name,
            number: updatedUser['number'] ?? current.number,
            gender: updatedUser['gender'] ?? current.gender,
            age: updatedUser['age'] ?? current.age,
            role: updatedUser['role'] ?? current.role,
          );
        }
      }
    }
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: user == null
            ? null
            : [
                IconButton(
                  icon: Icon(_editing ? Icons.close : Icons.edit),
                  tooltip: _editing ? 'Cancel' : 'Edit Profile',
                  onPressed: () => setState(() => _editing = !_editing),
                  style: IconButton.styleFrom(
                    backgroundColor: theme.colorScheme.surface.withOpacity(0.2),
                    foregroundColor: theme.colorScheme.onSurface,
                  ),
                ),
              ],
      ),
      body: user == null
          ? const Center(child: Text('No user data found.'))
          : Container(
              width: double.infinity,
              height: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [theme.colorScheme.background, theme.colorScheme.surface]
                      : [theme.colorScheme.primaryContainer.withOpacity(0.3), theme.colorScheme.background],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 100, 24, 24),
                child: Column(
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: theme.colorScheme.surface, width: 4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: CircleAvatar(
                            radius: 64,
                            backgroundColor: theme.colorScheme.surfaceVariant,
                            backgroundImage: user.profileImageUrl != null && user.profileImageUrl!.isNotEmpty
                                ? NetworkImage(user.profileImageUrl!)
                                : null,
                            child: user.profileImageUrl == null || user.profileImageUrl!.isEmpty
                                ? Text(
                                    user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
                                    style: theme.textTheme.displayMedium?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        if (! _editing) ...[ // Only show edit icon when not editing, or maybe always? Original code showed it. Use logic:
                          Positioned(
                              bottom: 0,
                              right: 0,
                              child: InkWell(
                                onTap: _uploading ? null : () => _pickAndUploadImage(user.userId),
                                borderRadius: BorderRadius.circular(20),
                                child: CircleAvatar(
                                  radius: 20,
                                  backgroundColor: theme.colorScheme.primary,
                                  child: _uploading
                                      ? const Padding(
                                          padding: EdgeInsets.all(4.0),
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                                ),
                              ),
                            ),
                          ],
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text(
                      user.name,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.email,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.textTheme.bodySmall?.color),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    
                    if (_editing) ...[
                      // Edit Mode Form
                      Card(
                        child: Padding(
                           padding: const EdgeInsets.all(24),
                           child: Column(
                             children: [
                               TextField(
                                controller: _nameController,
                                decoration: const InputDecoration(labelText: 'Full Name', prefixIcon: Icon(Icons.person_outline)),
                               ),
                               const SizedBox(height: 16),
                               TextField(
                                controller: _numberController,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(labelText: 'Phone Number', prefixIcon: Icon(Icons.phone_outlined)),
                               ),
                               const SizedBox(height: 16),
                               DropdownButtonFormField<String>(
                                value: _selectedGender,
                                items: _genders.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                                onChanged: (val) => setState(() => _selectedGender = val),
                                decoration: const InputDecoration(labelText: 'Gender', prefixIcon: Icon(Icons.wc)),
                               ),
                               const SizedBox(height: 16),
                               TextField(
                                controller: _ageController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Age', prefixIcon: Icon(Icons.cake_outlined)),
                               ),
                               const SizedBox(height: 16),
                               DropdownButtonFormField<String>(
                                value: _selectedRole,
                                items: _roles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                                onChanged: (val) => setState(() => _selectedRole = val),
                                decoration: const InputDecoration(labelText: 'Role', prefixIcon: Icon(Icons.badge_outlined)),
                               ),
                               const SizedBox(height: 24),
                               ElevatedButton.icon(
                                icon: const Icon(Icons.save),
                                label: const Text('Save Changes'),
                                onPressed: () => _saveProfile(user.userId),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: theme.colorScheme.onPrimary,
                                  minimumSize: const Size(double.infinity, 50),
                                ),
                               ),
                             ],
                           ),
                        ),
                      ),
                    ] else ...[
                      // View Mode Details
                       Card(
                         clipBehavior: Clip.antiAlias,
                         child: Column(
                           children: [
                             _buildDetailTile(context, Icons.phone_outlined, 'Phone', user.number ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.wc, 'Gender', user.gender ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.cake_outlined, 'Age', user.age?.toString() ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.badge_outlined, 'Role', user.role ?? 'Not set'),
                             _buildDivider(theme),
                             if (user.linkedDeviceId != null) ...[
                               _buildDetailTile(context, Icons.devices, 'Linked Device', user.linkedDeviceId!),
                               _buildDivider(theme),
                             ],
                             _buildDetailTile(context, Icons.calendar_today_outlined, 'Joined', user.createdAt != null ? _formatDate(user.createdAt!) : 'Unknown'),
                           ],
                         ),
                       ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildDetailTile(BuildContext context, IconData icon, String label, String value) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
    );
  }

  Widget _buildDivider(ThemeData theme) {
    return Divider(height: 1, thickness: 1, color: theme.colorScheme.surfaceVariant.withOpacity(0.5));
  }
}

