import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/components/aira_action_toast.dart';
import '../../../core/components/offline_sync_status_pill.dart';
import '../../../core/components/user_avatar_widget.dart';
import '../../../core/theme/theme_provider.dart';
import '../../admin/data/admin_repository.dart';
import '../../auth/application/auth_provider.dart';
import '../../chat/application/chat_provider.dart';
import '../../chat/presentation/chat_list_screen.dart';
import '../data/super_admin_repository.dart';
import 'super_admin_theme.dart';
import '../../../core/components/app_logo.dart';
import 'tabs/super_admin_overview_tab.dart';
import 'tabs/super_admin_campuses_tab.dart';
import 'tabs/super_admin_admins_tab.dart';
import 'tabs/super_admin_security_tab.dart';
import 'tabs/super_admin_profile_tab.dart';
import '../../../core/utils/institutional_id_helper.dart';

class SuperAdminPortalScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;

  const SuperAdminPortalScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<SuperAdminPortalScreen> createState() =>
      _SuperAdminPortalScreenState();
}

class _SuperAdminPortalScreenState
    extends ConsumerState<SuperAdminPortalScreen> {
  late int _activeTabIndex;
  bool _isSidebarCollapsed = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.initialTabIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(schoolsListProvider.notifier).loadSchools();
      ref.read(schoolAdminsProvider.notifier).loadAdmins();
    });
  }

  void _openAddCampusDialog(GovernanceTheme gTheme) {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    String selectedStatus = 'active';
    String? selectedAdminId;
    bool isCodeManuallyEdited = false;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final admins = ref.watch(schoolAdminsProvider);
            final schools = ref.watch(schoolsListProvider);

            void autoGenerateCode() {
              if (!isCodeManuallyEdited) {
                final existingCodes = schools
                    .map((s) => s['code']?.toString() ?? '')
                    .toList();
                final generated = InstitutionalIdHelper.generateCampusCode(
                  campusName: nameCtrl.text,
                  existingCodes: existingCodes,
                );
                if (codeCtrl.text != generated) {
                  codeCtrl.text = generated;
                }
              }
            }

            return AlertDialog(
              backgroundColor: gTheme.surfaceElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: gTheme.primarySubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: gTheme.primaryBorder),
                    ),
                    child: Icon(
                      Icons.add_business_outlined,
                      color: gTheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Register New Campus / School',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: gTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Provision a multi-tenant institutional school campus with dedicated school_id scoping.',
                        style: TextStyle(
                          fontSize: 13,
                          color: gTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: nameCtrl,
                        maxLength: 80,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        onChanged: (val) {
                          setDialogState(() {
                            autoGenerateCode();
                          });
                        },
                        decoration: InputDecoration(
                          labelText: 'School / Campus Name *',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.school_outlined,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: codeCtrl,
                        maxLength: 15,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        textCapitalization: TextCapitalization.characters,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        onChanged: (val) {
                          setDialogState(() {
                            isCodeManuallyEdited = true;
                          });
                        },
                        decoration: InputDecoration(
                          labelText: 'School Identifier Code *',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          helperText: isCodeManuallyEdited
                              ? 'Custom code entered (Auto-sync paused)'
                              : 'Auto-generated institutional code',
                          helperStyle: TextStyle(
                            fontSize: 11,
                            color: isCodeManuallyEdited
                                ? Colors.amber.shade700
                                : gTheme.primary,
                          ),
                          prefixIcon: Icon(
                            Icons.tag_rounded,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          suffixIcon: isCodeManuallyEdited
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Reset to auto-generated code',
                                  onPressed: () {
                                    setDialogState(() {
                                      isCodeManuallyEdited = false;
                                      autoGenerateCode();
                                    });
                                  },
                                )
                              : Container(
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: gTheme.primarySubtle,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: gTheme.primaryBorder,
                                    ),
                                  ),
                                  child: Text(
                                    'AUTO',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: gTheme.primary,
                                    ),
                                  ),
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: addressCtrl,
                        maxLength: 150,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Campus Physical Address',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.location_on_outlined,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Builder(
                        builder: (context) {
                          final isNarrowForm =
                              MediaQuery.sizeOf(context).width < 500;
                          final statusField = DropdownButtonFormField<String>(
                            initialValue: selectedStatus,
                            isExpanded: true,
                            dropdownColor: gTheme.surfaceElevated,
                            style: TextStyle(
                              color: gTheme.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Operational Status',
                              labelStyle: TextStyle(
                                color: gTheme.textSecondary,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'active',
                                child: Text(
                                  'Active Campus',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'inactive',
                                child: Text(
                                  'Inactive / Onboarding',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            onChanged: (val) => setDialogState(
                              () => selectedStatus = val ?? 'active',
                            ),
                          );

                          final availableAdmins = admins
                              .where(
                                (a) => !schools.any(
                                  (s) => s['admin_id'] == a['id'],
                                ),
                              )
                              .toList();

                          final adminField = DropdownButtonFormField<String?>(
                            initialValue: selectedAdminId,
                            isExpanded: true,
                            dropdownColor: gTheme.surfaceElevated,
                            style: TextStyle(
                              color: gTheme.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Assigned Administrator',
                              labelStyle: TextStyle(
                                color: gTheme.textSecondary,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: null,
                                child: Text(
                                  'None (Assign Later)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ...admins.map((a) {
                                final aId = a['id'] as String;
                                final assignedSchool = schools.firstWhere(
                                  (s) => s['admin_id'] == aId,
                                  orElse: () => <String, dynamic>{},
                                );
                                final isAssigned = assignedSchool.isNotEmpty;
                                final aName =
                                    a['full_name'] as String? ?? 'Admin';

                                if (isAssigned) {
                                  final sCode = assignedSchool['code'] ?? '';
                                  return DropdownMenuItem<String?>(
                                    value: aId,
                                    enabled: false,
                                    child: Text(
                                      '$aName (Assigned to $sCode)',
                                      style: TextStyle(
                                        color: gTheme.textMuted,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }

                                return DropdownMenuItem<String?>(
                                  value: aId,
                                  child: Text(
                                    '$aName (Available)',
                                    style: TextStyle(
                                      color: gTheme.textPrimary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }),
                            ],
                            onChanged: (val) =>
                                setDialogState(() => selectedAdminId = val),
                          );

                          final adminHelpBanner = availableAdmins.isEmpty
                              ? Container(
                                  margin: const EdgeInsets.only(top: 8),
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Colors.amber.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.info_outline,
                                            size: 16,
                                            color: Colors.amber,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'All existing administrator accounts are already assigned to other campuses. Each campus requires a dedicated administrator.',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: gTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      InkWell(
                                        onTap: () {
                                          Navigator.of(dialogCtx).pop();
                                          _openAddAdminDialog(gTheme);
                                        },
                                        child: Text(
                                          '+ Register New Administrator Account',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: gTheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink();

                          if (isNarrowForm) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                statusField,
                                const SizedBox(height: 12),
                                adminField,
                                adminHelpBanner,
                              ],
                            );
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: statusField),
                                  const SizedBox(width: 12),
                                  Expanded(child: adminField),
                                ],
                              ),
                              adminHelpBanner,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: gTheme.textSecondary),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: gTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    final code = codeCtrl.text.trim().toUpperCase();
                    if (name.isEmpty || code.isEmpty) {
                      AiraActionToast.showWarning(
                        context,
                        title: 'Validation Error',
                        message: 'School name and code are required.',
                      );
                      return;
                    }

                    // Check if code is already in use
                    final existingSchools = ref.read(schoolsListProvider);
                    if (existingSchools.any(
                      (s) =>
                          (s['code']?.toString().toUpperCase() ?? '') == code,
                    )) {
                      AiraActionToast.showWarning(
                        context,
                        title: 'Identifier Code Exists',
                        message:
                            'The campus identifier code "$code" is already taken. Please enter or generate a unique code.',
                      );
                      return;
                    }

                    // Strict validation: Check if selected admin is already assigned elsewhere
                    if (selectedAdminId != null) {
                      final conflict = existingSchools.firstWhere(
                        (s) => s['admin_id'] == selectedAdminId,
                        orElse: () => <String, dynamic>{},
                      );
                      if (conflict.isNotEmpty) {
                        AiraActionToast.showWarning(
                          context,
                          title: 'Administrator Unavailable',
                          message:
                              'This account is already a campus admin in ${conflict['name']} (${conflict['code']}). Each campus requires a dedicated administrator. Please register or select another account.',
                        );
                        return;
                      }
                    }

                    Navigator.of(dialogCtx).pop();
                    try {
                      await ref
                          .read(schoolsListProvider.notifier)
                          .addSchool(
                            name: name,
                            code: code,
                            address: addressCtrl.text.trim(),
                            adminId: selectedAdminId,
                            status: selectedStatus,
                          );
                      ref.invalidate(superAdminStatsProvider);
                      if (context.mounted) {
                        AiraActionToast.showSuccess(
                          context,
                          title: 'Campus Registered',
                          message:
                              'Registered campus "$name" ($code) successfully.',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        AiraActionToast.showError(
                          context,
                          title: 'Registration Failed',
                          message: 'Error registering campus: $e',
                        );
                      }
                    }
                  },
                  child: const Text('Register Campus'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openAddAdminDialog(GovernanceTheme gTheme) {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String selectedRole = 'admin';
    String selectedSchool = 'sch_main';
    bool isSubmitting = false;
    bool obscurePass = true;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final schools = ref.watch(schoolsListProvider);
            return AlertDialog(
              backgroundColor: gTheme.surfaceElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: gTheme.primarySubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: gTheme.primaryBorder),
                    ),
                    child: Icon(
                      Icons.person_add_outlined,
                      color: gTheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Provision Administrator Account',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        color: gTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Provision access credentials for a campus administrator or system super-admin.',
                        style: TextStyle(
                          fontSize: 13,
                          color: gTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: nameCtrl,
                        maxLength: 50,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Full Name *',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.badge_outlined,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: emailCtrl,
                        maxLength: 50,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        keyboardType: TextInputType.emailAddress,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Official Email *',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.email_outlined,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: userCtrl,
                        maxLength: 30,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Username (Optional)',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.alternate_email,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: passCtrl,
                        maxLength: 16,
                        buildCounter:
                            (
                              context, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                        obscureText: obscurePass,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Temporary Password *',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.lock_outline,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.auto_awesome,
                                  size: 18,
                                  color: gTheme.primary,
                                ),
                                tooltip: 'Auto-Generate Password',
                                onPressed: () {
                                  final gen =
                                      'Admin@${DateTime.now().millisecondsSinceEpoch % 10000}!';
                                  passCtrl.text = gen;
                                  setDialogState(() {});
                                },
                              ),
                              IconButton(
                                icon: Icon(
                                  obscurePass
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                  size: 18,
                                  color: gTheme.textSecondary,
                                ),
                                tooltip: obscurePass
                                    ? 'Show Password'
                                    : 'Hide Password',
                                onPressed: () {
                                  setDialogState(
                                    () => obscurePass = !obscurePass,
                                  );
                                },
                              ),
                            ],
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        isExpanded: true,
                        dropdownColor: gTheme.surfaceElevated,
                        style: TextStyle(
                          color: gTheme.textPrimary,
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Administrative Authority',
                          labelStyle: TextStyle(color: gTheme.textSecondary),
                          prefixIcon: Icon(
                            Icons.security,
                            size: 18,
                            color: gTheme.textSecondary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'admin',
                            child: Text(
                              'Campus Administrator (Single Campus)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'super_admin',
                            child: Text(
                              'Super Administrator (Global Master)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedRole = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      if (selectedRole == 'admin' && schools.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue:
                              schools.any((s) => s['id'] == selectedSchool)
                              ? selectedSchool
                              : 'unassigned',
                          isExpanded: true,
                          dropdownColor: gTheme.surfaceElevated,
                          style: TextStyle(
                            color: gTheme.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Assigned Campus Scope',
                            labelStyle: TextStyle(color: gTheme.textSecondary),
                            prefixIcon: Icon(
                              Icons.account_balance_outlined,
                              size: 18,
                              color: gTheme.textSecondary,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: 'unassigned',
                              child: Text(
                                'None (Unassigned - Ready for new campus)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ...schools.map((s) {
                              final hasAdmin =
                                  s['admin_id'] != null &&
                                  s['admin_id'].toString().isNotEmpty;
                              return DropdownMenuItem(
                                value: s['id'] as String,
                                child: Text(
                                  '${s['name']} (${s['code']})${hasAdmin ? " [Assigned]" : " [Vacant]"}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedSchool = val);
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: gTheme.textSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          final email = emailCtrl.text.trim();
                          final pass = passCtrl.text;
                          if (name.isEmpty || email.isEmpty || pass.isEmpty) {
                            AiraActionToast.showWarning(
                              context,
                              title: 'Validation Error',
                              message:
                                  'Name, email, and password are required.',
                            );
                            return;
                          }
                          setDialogState(() => isSubmitting = true);
                          Navigator.of(dialogCtx).pop();

                          final schoolsList = ref.read(schoolsListProvider);
                          final chosenCampus = schoolsList.firstWhere(
                            (s) =>
                                s['id'] ==
                                (selectedRole == 'super_admin'
                                    ? 'sch_main'
                                    : selectedSchool),
                            orElse: () => {
                              'name': 'Unassigned (Floating Admin)',
                              'code': 'NONE',
                            },
                          );
                          final resolvedCampusName =
                              selectedRole == 'super_admin'
                              ? 'Global Master Jurisdiction (All Campuses)'
                              : (selectedSchool == 'unassigned'
                                    ? 'Unassigned (Ready for assignment)'
                                    : '${chosenCampus['name']} (${chosenCampus['code']})');

                          final targetSchoolScope =
                              selectedRole == 'super_admin'
                              ? 'sch_main'
                              : (selectedSchool == 'unassigned'
                                    ? null
                                    : selectedSchool);

                          try {
                            await ref
                                .read(schoolAdminsProvider.notifier)
                                .addAdmin(
                                  fullName: name,
                                  email: email,
                                  password: pass,
                                  username: userCtrl.text.trim().isNotEmpty
                                      ? userCtrl.text.trim()
                                      : null,
                                  role: selectedRole,
                                  schoolId: targetSchoolScope,
                                );
                            ref.invalidate(superAdminStatsProvider);
                            if (context.mounted) {
                              _showProvisionedCredentialsDialog(
                                context: context,
                                gTheme: gTheme,
                                fullName: name,
                                email: email,
                                username: userCtrl.text.trim().isNotEmpty
                                    ? userCtrl.text.trim()
                                    : email.split('@').first,
                                temporaryPassword: pass,
                                role: selectedRole,
                                campusName: resolvedCampusName,
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              AiraActionToast.showError(
                                context,
                                title: 'Provisioning Failed',
                                message: 'Error provisioning administrator: $e',
                              );
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: gTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Provision Admin'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showProvisionedCredentialsDialog({
    required BuildContext context,
    required GovernanceTheme gTheme,
    required String fullName,
    required String email,
    required String username,
    required String temporaryPassword,
    required String role,
    required String campusName,
  }) {
    final roleTitle = role == 'super_admin'
        ? 'Super Administrator'
        : 'Campus Administrator';
    final credentialsText =
        '''
AIRAMP ACCESS CREDENTIALS
Role: $roleTitle
Full Name: $fullName
Username: $username
Email: $email
Temporary Password: $temporaryPassword
Campus Scope: $campusName
Portal Login: https://aira-app-database.web.app/#/login?role=admin
''';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: gTheme.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: gTheme.primarySubtle,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.mark_email_read_outlined,
                color: gTheme.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Administrator Provisioned',
                    style: TextStyle(
                      color: gTheme.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    'Credentials generated & email queued',
                    style: TextStyle(color: gTheme.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: gTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: gTheme.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: gTheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'An invitation email with access credentials and the portal URL has been queued to $email. You may also copy these details directly below.',
                        style: TextStyle(
                          fontSize: 12,
                          color: gTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: gTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: gTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSummaryRow(gTheme, 'Role', roleTitle),
                    const Divider(height: 14),
                    _buildSummaryRow(gTheme, 'Name', fullName),
                    const Divider(height: 14),
                    _buildSummaryRow(gTheme, 'Email', email),
                    const Divider(height: 14),
                    _buildSummaryRow(gTheme, 'Username', username),
                    const Divider(height: 14),
                    _buildSummaryRow(gTheme, 'Campus Scope', campusName),
                    const Divider(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Temporary Password',
                          style: TextStyle(
                            fontSize: 12,
                            color: gTheme.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Row(
                          children: [
                            SelectableText(
                              temporaryPassword,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: gTheme.primary,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: const Icon(Icons.copy, size: 16),
                              tooltip: 'Copy password',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: temporaryPassword),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Password copied to clipboard',
                                    ),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            icon: const Icon(Icons.copy_all, size: 16),
            label: const Text('Copy All Credentials'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: credentialsText));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Full credentials copied to clipboard'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: gTheme.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(GovernanceTheme gTheme, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: gTheme.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: SelectableText(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: gTheme.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  void _confirmLogout(BuildContext context, GovernanceTheme gTheme) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: gTheme.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.logout_rounded, color: gTheme.dangerText, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Sign Out from Governance Portal',
                style: TextStyle(
                  color: gTheme.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to end your Super Administrator session?',
          style: TextStyle(color: gTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: gTheme.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: gTheme.dangerText,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              await ref.read(authProvider.notifier).logout();
              if (context.mounted) context.go('/login');
            },
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  String _getTabTitle(int index) {
    switch (index) {
      case 0:
        return 'Overview & Metrics';
      case 1:
        return 'Campuses & Schools';
      case 2:
        return 'Administrator Accounts';
      case 3:
        return 'Security & Activity History';
      case 4:
        return 'My Profile & Account';
      case 5:
        return 'Messages & Chat';
      default:
        return 'Admin Portal';
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeState = ref.watch(themeProvider);
    final isDark = themeState.isDark;
    final gTheme = GovernanceTheme(isDark);
    final currentUser = ref.watch(authProvider);

    final navItems = [
      _NavDescriptor(
        'Overview & Metrics',
        Icons.dashboard_outlined,
        Icons.dashboard_rounded,
        0,
      ),
      _NavDescriptor(
        'Campuses & Schools',
        Icons.account_balance_outlined,
        Icons.account_balance_rounded,
        1,
      ),
      _NavDescriptor(
        'Administrator Accounts',
        Icons.admin_panel_settings_outlined,
        Icons.admin_panel_settings_rounded,
        2,
      ),
      _NavDescriptor(
        'Security & Activity Log',
        Icons.verified_user_outlined,
        Icons.verified_user_rounded,
        3,
      ),
      _NavDescriptor(
        'Messages & Chat',
        Icons.chat_bubble_outline_rounded,
        Icons.chat_bubble_rounded,
        5,
        isChat: true,
      ),
      _NavDescriptor(
        'My Profile & Account',
        Icons.manage_accounts_outlined,
        Icons.manage_accounts_rounded,
        4,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;
        final isTablet =
            constraints.maxWidth >= 768 && constraints.maxWidth < 1080;
        final effectiveCollapsed = isTablet || _isSidebarCollapsed;

        if (isMobile) {
          return Scaffold(
            backgroundColor: gTheme.canvas,
            appBar: AppBar(
              backgroundColor: gTheme.surface,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: Builder(
                builder: (drawerCtx) => IconButton(
                  icon: Icon(Icons.menu_rounded, color: gTheme.textPrimary),
                  tooltip: 'Open Governance Navigation',
                  onPressed: () => Scaffold.of(drawerCtx).openDrawer(),
                ),
              ),
              title: Row(
                children: [
                  AppLogo.mark(size: 24, isDark: isDark),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _getTabTitle(_activeTabIndex),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: gTheme.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              actions: [
                if (!kIsWeb)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: OfflineSyncStatusPill(compact: true),
                  ),
                IconButton(
                  tooltip: 'Messages & Chat',
                  icon: Builder(
                    builder: (context) {
                      final unread = ref.watch(chatProvider).totalUnreadCount;
                      final icon = Icon(
                        _activeTabIndex == 5
                            ? Icons.chat_bubble_rounded
                            : Icons.chat_bubble_outline_rounded,
                        color: _activeTabIndex == 5
                            ? gTheme.primary
                            : gTheme.textPrimary,
                      );
                      return unread > 0
                          ? Badge.count(count: unread, child: icon)
                          : icon;
                    },
                  ),
                  onPressed: () => setState(() => _activeTabIndex = 5),
                ),
                IconButton(
                  icon: Icon(
                    isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    color: gTheme.textPrimary,
                  ),
                  tooltip: isDark
                      ? 'Switch to Light Mode'
                      : 'Switch to Dark Mode',
                  onPressed: () =>
                      ref.read(themeProvider.notifier).toggleTheme(),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Super Admin Account',
                  offset: const Offset(0, 48),
                  color: gTheme.surfaceElevated,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: gTheme.border),
                  ),
                  icon: UserAvatarWidget(
                    imageSource: currentUser?.profileImage,
                    fallbackInitial: currentUser?.fullName.isNotEmpty == true
                        ? currentUser!.fullName[0].toUpperCase()
                        : 'S',
                    size: 28,
                    backgroundColor: gTheme.primarySubtle,
                    textColor: gTheme.primary,
                  ),
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      enabled: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentUser?.fullName ?? 'Super Administrator',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: gTheme.textPrimary,
                            ),
                          ),
                          Text(
                            currentUser?.email ?? 'Master Governance',
                            style: TextStyle(
                              fontSize: 11,
                              color: gTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'logout',
                      child: Row(
                        children: [
                          Icon(
                            Icons.logout_rounded,
                            size: 16,
                            color: gTheme.dangerText,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Sign Out',
                            style: TextStyle(
                              fontSize: 13,
                              color: gTheme.dangerText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (val) {
                    if (val == 'logout') {
                      _confirmLogout(context, gTheme);
                    }
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
            drawer: Drawer(
              backgroundColor: gTheme.surface,
              child: _buildSidebarContent(
                gTheme: gTheme,
                isCollapsed: false,
                isDrawer: true,
                currentUser: currentUser,
                navItems: navItems,
              ),
            ),
            body: _buildActiveTabContent(gTheme),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: gTheme.surface,
                border: Border(top: BorderSide(color: gTheme.border, width: 1)),
              ),
              child: SafeArea(
                top: false,
                child: NavigationBar(
                  backgroundColor: gTheme.surface,
                  elevation: 0,
                  selectedIndex: _activeTabIndex < 5 ? _activeTabIndex : 0,
                  onDestinationSelected: (idx) {
                    setState(() => _activeTabIndex = idx);
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard_rounded),
                      label: 'Overview',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.account_balance_outlined),
                      selectedIcon: Icon(Icons.account_balance_rounded),
                      label: 'Campuses',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.admin_panel_settings_outlined),
                      selectedIcon: Icon(Icons.admin_panel_settings_rounded),
                      label: 'Admins',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.verified_user_outlined),
                      selectedIcon: Icon(Icons.verified_user_rounded),
                      label: 'Security',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.manage_accounts_outlined),
                      selectedIcon: Icon(Icons.manage_accounts_rounded),
                      label: 'Profile',
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: gTheme.canvas,
          body: Row(
            children: [
              // ── Persistent Responsive Sidebar ──
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: effectiveCollapsed ? 76 : 260,
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  color: gTheme.surface,
                  border: Border(
                    right: BorderSide(color: gTheme.border, width: 1),
                  ),
                ),
                child: OverflowBox(
                  minWidth: 76,
                  maxWidth: 260,
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 260,
                    child: _buildSidebarContent(
                      gTheme: gTheme,
                      isCollapsed: effectiveCollapsed,
                      isDrawer: false,
                      currentUser: currentUser,
                      navItems: navItems,
                    ),
                  ),
                ),
              ),

              // ── Main Work Area ──
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Governance Bar
                    _buildTopBar(context, gTheme, currentUser),
                    // Active Tab Content
                    Expanded(child: _buildActiveTabContent(gTheme)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveTabContent(GovernanceTheme gTheme) {
    // Enforce mandatory first-login password change even on internal tab switches
    if (ref.watch(authProvider)?.mustChangePassword == true) {
      return const SuperAdminProfileTab();
    }
    switch (_activeTabIndex) {
      case 0:
        return SuperAdminOverviewTab(
          onNavigateTab: (index) => setState(() => _activeTabIndex = index),
          onOpenAddCampusDialog: () => _openAddCampusDialog(gTheme),
          onOpenAddAdminDialog: () => _openAddAdminDialog(gTheme),
        );
      case 1:
        return SuperAdminCampusesTab(
          onOpenAddCampusDialog: () => _openAddCampusDialog(gTheme),
        );
      case 2:
        return SuperAdminAdminsTab(
          onOpenAddAdminDialog: () => _openAddAdminDialog(gTheme),
        );
      case 3:
        return SuperAdminSecurityTab();
      case 4:
        return const SuperAdminProfileTab();
      case 5:
        return const ChatListScreen();
      default:
        return SuperAdminOverviewTab(
          onNavigateTab: (index) => setState(() => _activeTabIndex = index),
          onOpenAddCampusDialog: () => _openAddCampusDialog(gTheme),
          onOpenAddAdminDialog: () => _openAddAdminDialog(gTheme),
        );
    }
  }

  Widget _buildTopBar(
    BuildContext context,
    GovernanceTheme gTheme,
    dynamic currentUser,
  ) {
    return Container(
      height: 64,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: gTheme.surface,
        border: Border(bottom: BorderSide(color: gTheme.border, width: 1)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: _isSidebarCollapsed
                ? 'Expand sidebar'
                : 'Collapse sidebar',
            icon: Icon(
              _isSidebarCollapsed
                  ? Icons.menu_open_rounded
                  : Icons.menu_rounded,
              color: gTheme.textSecondary,
              size: 20,
            ),
            onPressed: () =>
                setState(() => _isSidebarCollapsed = !_isSidebarCollapsed),
          ),
          const SizedBox(width: 8),
          if (_isSidebarCollapsed ||
              MediaQuery.of(context).size.width < 1024) ...[
            AppLogo.mark(size: 30, isDark: gTheme.isDark),
            const SizedBox(width: 8),
          ],

          // Breadcrumb Title
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Admin Portal',
                style: TextStyle(
                  fontSize: 13,
                  color: gTheme.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: gTheme.textMuted,
                ),
              ),
              Text(
                _getTabTitle(_activeTabIndex),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: gTheme.textPrimary,
                ),
              ),
            ],
          ),

          const Spacer(),

          // Offline-Sync Status Indicator (Mobile Only)
          if (!kIsWeb) ...[
            const OfflineSyncStatusPill(),
            const SizedBox(width: 14),
          ],

          // Theme Toggle
          Container(
            decoration: BoxDecoration(
              color: gTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: gTheme.border),
            ),
            child: IconButton(
              iconSize: 18,
              tooltip: gTheme.isDark
                  ? 'Switch to Light Mode'
                  : 'Switch to Dark Mode',
              icon: Icon(
                gTheme.isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                color: gTheme.textPrimary,
              ),
              onPressed: () => ref.read(themeProvider.notifier).toggleTheme(),
            ),
          ),
          const SizedBox(width: 14),

          // Formal Institutional Role Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: gTheme.primarySubtle,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: gTheme.primaryBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shield_outlined, size: 13, color: gTheme.primary),
                const SizedBox(width: 6),
                Text(
                  'SUPER ADMIN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: gTheme.primary,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarContent({
    required GovernanceTheme gTheme,
    required bool isCollapsed,
    required bool isDrawer,
    required dynamic currentUser,
    required List<_NavDescriptor> navItems,
  }) {
    return Column(
      children: [
        // Brand Header
        Container(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: gTheme.border, width: 1)),
          ),
          child: Row(
            children: [
              AppLogo.mark(size: 36, isDark: gTheme.isDark),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: isCollapsed ? 0.0 : 1.0,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AIRAMP',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: gTheme.textPrimary,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        'Institutional Governance',
                        style: TextStyle(
                          fontSize: 11,
                          color: gTheme.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Navigation Items List
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            itemCount: navItems.length,
            itemBuilder: (context, index) {
              final item = navItems[index];
              final isSelected = _activeTabIndex == item.tabIndex;
              final unreadChatCount = item.isChat
                  ? ref.watch(chatProvider).totalUnreadCount
                  : 0;

              final iconWidget = Icon(
                isSelected ? item.activeIcon : item.icon,
                color: isSelected ? gTheme.primary : gTheme.textSecondary,
                size: 19,
              );

              final navItemWidget = InkWell(
                onTap: () {
                  if (isDrawer) Navigator.pop(context);
                  setState(() => _activeTabIndex = item.tabIndex);
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? gTheme.primarySubtle
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: isSelected
                        ? Border.all(color: gTheme.primaryBorder)
                        : Border.all(color: Colors.transparent),
                  ),
                  child: Row(
                    children: [
                      // Active indicator bar
                      Container(
                        width: 3.5,
                        height: 20,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? gTheme.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Center(
                          child: (isCollapsed && unreadChatCount > 0)
                              ? Badge.count(
                                  count: unreadChatCount,
                                  child: iconWidget,
                                )
                              : iconWidget,
                        ),
                      ),
                      Expanded(
                        child: Opacity(
                          opacity: isCollapsed ? 0.0 : 1.0,
                          child: Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isSelected
                                  ? gTheme.textPrimary
                                  : gTheme.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if (!isCollapsed && unreadChatCount > 0)
                        Container(
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: gTheme.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            unreadChatCount > 99 ? '99+' : '$unreadChatCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );

              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: isCollapsed
                    ? Tooltip(message: item.title, child: navItemWidget)
                    : navItemWidget,
              );
            },
          ),
        ),

        // Bottom User Card & Sign Out
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            color: gTheme.surface,
            border: Border(top: BorderSide(color: gTheme.border, width: 1)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () {
                  if (isDrawer) Navigator.pop(context);
                  setState(() => _activeTabIndex = 4);
                },
                borderRadius: BorderRadius.circular(10),
                child: Tooltip(
                  message: 'My Profile & Account',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _activeTabIndex == 4
                          ? gTheme.primarySubtle
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _activeTabIndex == 4
                            ? gTheme.primaryBorder
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 36,
                          child: Center(
                            child: UserAvatarWidget(
                              imageSource: currentUser?.profileImage,
                              fallbackInitial:
                                  currentUser?.fullName.isNotEmpty == true
                                  ? currentUser!.fullName[0].toUpperCase()
                                  : 'S',
                              size: 32,
                              backgroundColor: gTheme.surfaceSubtle,
                              textColor: gTheme.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Opacity(
                            opacity: isCollapsed ? 0.0 : 1.0,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          currentUser?.fullName ??
                                              'Super Administrator',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: _activeTabIndex == 4
                                                ? gTheme.primary
                                                : gTheme.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 13,
                                        color: _activeTabIndex == 4
                                            ? gTheme.primary
                                            : gTheme.textMuted,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    currentUser?.email ??
                                        'evangelistachristian88@gmail.com',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: gTheme.textMuted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () => _confirmLogout(context, gTheme),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: gTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: gTheme.border),
                  ),
                  child: isCollapsed
                      ? Tooltip(
                          message: 'Sign Out',
                          child: Center(
                            child: Icon(
                              Icons.logout_rounded,
                              size: 16,
                              color: gTheme.textSecondary,
                            ),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.logout_rounded,
                              size: 15,
                              color: gTheme.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Sign Out',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: gTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NavDescriptor {
  final String title;
  final IconData icon;
  final IconData activeIcon;
  final int tabIndex;
  final bool isChat;

  _NavDescriptor(
    this.title,
    this.icon,
    this.activeIcon,
    this.tabIndex, {
    this.isChat = false,
  });
}
