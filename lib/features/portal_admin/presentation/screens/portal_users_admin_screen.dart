import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../app/di/providers.dart';
import '../../../../core/portal_links/portal_link_catalog_repository.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared_widgets/change_password_dialog.dart';
import '../../../../shared_widgets/gradient_filled_button.dart';
import '../../../../shared_widgets/page_header.dart';
import '../../data/portal_admin_repository_impl.dart';
import '../../domain/entities/admin_activation_request.dart';
import '../../domain/entities/admin_audit_log.dart';
import '../../domain/entities/admin_device.dart';
import '../../domain/entities/admin_portal_user.dart';
import '../../domain/entities/admin_portal_link.dart';
import '../../domain/entities/portal_link_catalog.dart';
import '../../domain/repositories/portal_admin_repository.dart';
import '../../../portal_auth/presentation/controllers/portal_auth_controllers.dart';
import '../../../../core/device_auth/device_account_binding_service.dart';
import 'portal_link_form_dialog.dart';

final portalAdminRepositoryProvider = Provider<PortalAdminRepository>(
  (ref) => PortalAdminRepositoryImpl(),
);

/// Admin-only: list every self-registered portal user, approve/revoke their
/// account, view/change their password, grant/revoke per-link access,
/// manage per-device tokens and revocations, and process activation requests.
class PortalUsersAdminScreen extends ConsumerStatefulWidget {
  const PortalUsersAdminScreen({super.key});

  @override
  ConsumerState<PortalUsersAdminScreen> createState() =>
      _PortalUsersAdminScreenState();
}

class _PortalUsersAdminScreenState extends ConsumerState<PortalUsersAdminScreen>
    with TickerProviderStateMixin {
  late final TabController _tabController;

  List<AdminPortalUser>? _users;
  List<AdminDevice>? _devices;
  List<AdminActivationRequest>? _requests;
  List<AdminAuditLog>? _auditLogs;
  List<AdminPortalLink>? _links;

  String? _userError;
  String? _deviceError;
  String? _requestError;
  String? _auditLogError;
  String? _linkError;

  bool _loadingDevices = false;
  bool _loadingRequests = false;
  bool _loadingAuditLogs = false;
  int? _selectedAuditUserId;

  // ── Search state ────────────────────────────────────────────────────────────
  final TextEditingController _userSearchCtrl = TextEditingController();
  final TextEditingController _deviceSearchCtrl = TextEditingController();
  final TextEditingController _requestSearchCtrl = TextEditingController();
  final TextEditingController _linkSearchCtrl = TextEditingController();
  String _userQuery = '';
  String _deviceQuery = '';
  String _requestQuery = '';
  String _linkQuery = '';

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _surfacePanel => _isDark ? AppColors.darkSurfacePanel : AppColors.surfacePanel;
  Color get _surfaceSunken => _isDark ? AppColors.darkSurfaceSunken : AppColors.surfaceSunken;
  Color get _lineBorder => _isDark ? AppColors.darkLineHairline : AppColors.lineHairline;
  Color get _primaryInk => _isDark ? AppColors.darkInkPrimary : AppColors.inkPrimary;
  Color get _secondaryInk => _isDark ? AppColors.darkInkSecondary : AppColors.inkSecondary;
  Color get _mutedInk => _isDark ? AppColors.darkInkMuted : AppColors.inkMuted;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (_tabController.index == 1 && _devices == null) _loadDevices();
      if (_tabController.index == 2 && _requests == null) _loadRequests();
      if (_tabController.index == 3 && _auditLogs == null) _loadAuditLogs();
      if (_tabController.index == 3) {
        if (_auditLogs == null) _loadAuditLogs();
        if (_users == null) _loadUsers();
      }
      if (_tabController.index == 4 && _links == null) _loadLinks();
    });
    _loadUsers();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _userSearchCtrl.dispose();
    _deviceSearchCtrl.dispose();
    _requestSearchCtrl.dispose();
    _linkSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    final result = await ref.read(portalAdminRepositoryProvider).listUsers();
    if (!mounted) return;
    setState(() {
      _users = result.valueOrNull;
      _userError = result.errorOrNull?.message;
    });
  }

  Future<void> _loadDevices() async {
    setState(() => _loadingDevices = true);
    final result = await ref.read(portalAdminRepositoryProvider).listDevices();
    if (!mounted) return;
    setState(() {
      _loadingDevices = false;
      _devices = result.valueOrNull;
      _deviceError = result.errorOrNull?.message;
    });
  }

  Future<void> _loadRequests() async {
    setState(() => _loadingRequests = true);
    final result = await ref
        .read(portalAdminRepositoryProvider)
        .listActivationRequests();
    if (!mounted) return;
    setState(() {
      _loadingRequests = false;
      _requests = result.valueOrNull;
      _requestError = result.errorOrNull?.message;
    });
  }

  Future<void> _loadAuditLogs() async {
    setState(() => _loadingAuditLogs = true);
    final result = await ref
        .read(portalAdminRepositoryProvider)
        .listAuditLogs(limit: 100);
    if (!mounted) return;
    setState(() {
      _loadingAuditLogs = false;
      _auditLogs = result.valueOrNull;
      _auditLogError = result.errorOrNull?.message;
    });
  }

  void _reloadCurrent() {
    switch (_tabController.index) {
      case 0:
        _loadUsers();
        break;
      case 1:
        _loadDevices();
        break;
      case 2:
        _loadRequests();
        break;
      case 3:
        _loadAuditLogs();
        if (_users == null) _loadUsers();
        break;
      case 4:
        _loadLinks();
        break;
    }
  }

  Future<void> _loadLinks() async {
    final result = await ref.read(portalAdminRepositoryProvider).listLinks();
    if (!mounted) return;
    setState(() {
      _links = result.valueOrNull;
      _linkError = result.errorOrNull?.message;
    });
  }

  Future<void> _editLink([AdminPortalLink? link]) async {
    final existingCategories = [
      if (_links != null)
        for (final item in _links!)
          if (item.tabName.trim().isNotEmpty) item.tabName.trim(),
    ];
    final value = await showDialog<LinkFormValue>(
      context: context,
      builder: (_) => PortalLinkFormDialog(
        link: link,
        existingCategories: existingCategories,
      ),
    );
    if (value == null || !mounted) return;
    final result = await ref.read(portalAdminRepositoryProvider).saveLink(
          key: link?.key,
          tabName: value.tabName,
          name: value.name,
          url: value.url,
          sortOrder: value.sortOrder,
          isActive: value.isActive,
        );
    if (!mounted) return;
    if (result.isSuccess) {
      if (value.image != null) {
        await ref.read(portalAdminRepositoryProvider).uploadLinkImage(
              key: result.valueOrNull!.key,
              image: value.image!,
            );
      }
      ref.invalidate(portalCatalogLinksProvider);
      ref.read(appRefreshSignalProvider.notifier).update((v) => v + 1);
      _loadLinks();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.errorOrNull?.message ?? 'Unable to save portal link.')));
    }
  }

  Future<void> _deleteLink(AdminPortalLink link) async {
    final result = await ref.read(portalAdminRepositoryProvider).deleteLink(link.key);
    if (!mounted) return;
    if (result.isSuccess) {
      ref.invalidate(portalCatalogLinksProvider);
      ref.read(appRefreshSignalProvider.notifier).update((v) => v + 1);
      _loadLinks();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.errorOrNull?.message ?? 'Unable to deactivate portal link.')));
    }
  }

  Future<void> _setActive(AdminPortalUser user, bool isActive) async {
    final result = await ref
        .read(portalAdminRepositoryProvider)
        .setActive(userId: user.id, isActive: isActive);
    if (!mounted) return;
    if (result.isSuccess) {
      _loadUsers();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to update account status.',
          ),
        ),
      );
    }
  }

  Future<void> _viewPassword(AdminPortalUser user) async {
    final result = await ref
        .read(portalAdminRepositoryProvider)
        .revealPassword(user.id);
    if (!mounted) return;
    if (!result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to load password.',
          ),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Password — ${user.fullName}'),
        content: SelectableText(
          result.valueOrNull!,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _changePassword(AdminPortalUser user) async {
    final newPassword = await showDialog<String>(
      context: context,
      builder: (_) => _ChangePasswordDialog(user: user),
    );
    if (newPassword == null || newPassword.isEmpty || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .setPassword(userId: user.id, newPassword: newPassword);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Password updated.')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to update password.',
          ),
        ),
      );
    }
  }

  Future<void> _editGrants(AdminPortalUser user) async {
    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _GrantsDialog(user: user, initialLinks: _links),
    );
    if (selected == null || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .setGrants(userId: user.id, linkKeys: selected.toList());
    if (!mounted) return;
    if (result.isSuccess) {
      _loadUsers();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to save grants.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteUser(AdminPortalUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete User?'),
        content: Text(
          'Are you sure you want to permanently delete user "${user.fullName}" (@${user.username})?\n\nThis will remove their account, portal grants, registered devices, and token access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.signalError),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete User'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .deleteUser(user.id);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('User "${user.fullName}" deleted successfully.'),
        ),
      );
      _loadUsers();
      _devices = null;
      _requests = null;
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to delete user.',
          ),
        ),
      );
    }
  }

  Future<void> _changeRole(AdminPortalUser user) async {
    final isCurrentAdmin = user.isAdmin;
    final targetRole = isCurrentAdmin ? 'user' : 'admin';
    final actionTitle = isCurrentAdmin
        ? 'Demote to Regular User'
        : 'Promote to Administrator';
    final actionDescription = isCurrentAdmin
        ? 'Are you sure you want to demote "${user.fullName}" (@${user.username}) to a regular user?\n\nThey will lose administrative privileges and will only access portals granted to them.'
        : 'Are you sure you want to promote "${user.fullName}" (@${user.username}) to Administrator?\n\nThey will receive full administrative access to manage users, devices, portal links, and settings.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(actionTitle),
        content: Text(actionDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(actionTitle),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .setRole(userId: user.id, role: targetRole);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Role for "${user.fullName}" updated to ${targetRole.toUpperCase()}.',
          ),
        ),
      );
      _loadUsers();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to update user role.',
          ),
        ),
      );
    }
  }

  Future<void> _releaseDeviceLock(AdminPortalUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Release Device Lock?'),
        content: Text(
          'Are you sure you want to release the device lock for "${user.fullName}" (@${user.username})?\n\n'
          'Current Bound Device: ${user.boundDeviceId}\n\n'
          'This will allow the user to log in on a new device. Their active session will be terminated immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange.shade800),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Release Lock'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .releaseDeviceLock(user.id);
    if (!mounted) return;
    if (result.isSuccess) {
      // If the current device was bound to this released user, purge local client binding cache
      final bindingService = ref.read(deviceAccountBindingServiceProvider);
      final bound = await bindingService.getBoundAccount();
      if (bound != null && (bound.userId == user.id || bound.username.toLowerCase() == user.username.toLowerCase())) {
        await bindingService.clearBinding();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Device lock released for "${user.fullName}".'),
        ),
      );
      _loadUsers();
      _loadDevices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to release device lock.',
          ),
        ),
      );
    }
  }

  Future<void> _revokeDevice(AdminDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Revoke Device Token?'),
        content: Text(
          'Are you sure you want to revoke access for device "${device.deviceId}" belonging to ${device.fullName}? The user will be blocked immediately until an activation request is approved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.signalError),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Revoke Token'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .revokeDevice(device.deviceId);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Device token revoked.')));
      _loadDevices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to revoke token.',
          ),
        ),
      );
    }
  }

  Future<void> _unlockDevice(AdminDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Unlock Device?'),
        content: Text(
          'Are you sure you want to unlock access for device "${device.deviceId}" (${device.machineFingerprint.isNotEmpty ? device.machineFingerprint : "Windows PC"}) belonging to ${device.fullName.isNotEmpty ? device.fullName : device.username}?\n\nThis will re-activate the device token and refresh monthly verification immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.signalCredit),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Unlock Device'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .unlockDevice(device.deviceId);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device unlocked successfully!')),
      );
      _loadDevices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to unlock device.',
          ),
        ),
      );
    }
  }

  Future<void> _assignDeviceUser(AdminDevice device) async {
    final users = _users;
    if (users == null || users.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No users available to assign.')),
      );
      return;
    }

    int? selectedUserId = device.userId > 0 ? device.userId : users.first.id;

    final assigned = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Assign User to Device'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select which user account should be assigned to this device (${device.machineFingerprint.isNotEmpty ? device.machineFingerprint : device.deviceId}):',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<int>(
                    initialValue: users.any((u) => u.id == selectedUserId)
                        ? selectedUserId
                        : users.first.id,
                    decoration: const InputDecoration(
                      labelText: 'Assigned User',
                      border: OutlineInputBorder(),
                    ),
                    items: users.map((u) {
                      return DropdownMenuItem<int>(
                        value: u.id,
                        child: Text('${u.fullName} (@${u.username})'),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedUserId = val);
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(selectedUserId),
                  child: const Text('Assign User'),
                ),
              ],
            );
          },
        );
      },
    );

    if (assigned == null || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .assignDeviceUser(
          deviceId: device.deviceId,
          userId: assigned,
          machineFingerprint: device.machineFingerprint,
        );

    if (!mounted) return;
    if (result.isSuccess) {
      final assignedUser = users.firstWhere(
        (u) => u.id == assigned,
        orElse: () => users.first,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Device successfully assigned to "${assignedUser.fullName}".',
          ),
        ),
      );
      _loadDevices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to assign user.',
          ),
        ),
      );
    }
  }

  Future<void> _approveRequest(AdminActivationRequest req) async {
    final result = await ref
        .read(portalAdminRepositoryProvider)
        .approveActivationRequest(req.requestId);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Activation request approved!')),
      );
      _loadRequests();
      _loadDevices();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to approve request.',
          ),
        ),
      );
    }
  }

  Future<void> _rejectRequest(AdminActivationRequest req) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Reject Activation Request'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Rejection Reason (optional)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text('Cancel'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.signalError,
              ),
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );

    if (reason == null || !mounted) return;

    final result = await ref
        .read(portalAdminRepositoryProvider)
        .rejectActivationRequest(req.requestId, reason: reason);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Activation request rejected.')),
      );
      _loadRequests();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Failed to reject request.',
          ),
        ),
      );
    }
  }

  Future<void> _showInstallerPasswordDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _InstallerPasswordDialog(),
    );
  }

  Future<void> _showTokenRestrictionDialog() async {
    final repository = ref.read(portalAdminRepositoryProvider);
    final result = await repository.getTokenRestrictionEnabled();
    if (!mounted) return;
    if (!result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorOrNull?.message ?? 'Unable to load token restriction.',
          ),
        ),
      );
      return;
    }
    var enabled = result.valueOrNull ?? true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Gateway Token Restriction'),
          content: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              enabled ? 'Restriction enabled' : 'Restriction disabled',
            ),
            subtitle: Text(
              enabled
                  ? 'Device ID and token are required.'
                  : 'Token validation accepts every request.',
            ),
            value: enabled,
            onChanged: (value) async {
              final saveResult = await repository.setTokenRestrictionEnabled(
                value,
              );
              if (!saveResult.isSuccess || !dialogContext.mounted) return;
              setDialogState(() => enabled = value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(appRefreshSignalProvider, (prev, next) {
      _reloadCurrent();
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Portal & Device Administration',
          icon: Icons.admin_panel_settings_outlined,
          accentColor: const Color(0xFF334155),
          actions: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentLedger,
                backgroundColor: AppColors.accentLedgerTint,
                side: const BorderSide(
                  color: AppColors.accentLedger,
                  width: 1.2,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(
                Icons.key_rounded,
                size: 16,
                color: AppColors.accentLedger,
              ),
              label: const Text(
                'Installer Password',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppColors.accentLedger,
                ),
              ),
              onPressed: _showInstallerPasswordDialog,
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentLedger,
                backgroundColor: AppColors.accentLedgerTint,
                side: const BorderSide(
                  color: AppColors.accentLedger,
                  width: 1.2,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(
                Icons.lock_reset_rounded,
                size: 16,
                color: AppColors.accentLedger,
              ),
              label: const Text(
                'Admin Password',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppColors.accentLedger,
                ),
              ),
              onPressed: () => showChangePasswordDialog(context),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.security_outlined, size: 16),
              label: const Text('Token Restriction'),
              onPressed: _showTokenRestrictionDialog,
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: _reloadCurrent,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        Container(
          decoration: BoxDecoration(
            color: _surfacePanel,
            border: Border(bottom: BorderSide(color: _lineBorder)),
          ),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: _isDark ? const Color(0xFF818CF8) : AppColors.accentIndigo,
            unselectedLabelColor: _secondaryInk,
            indicatorColor: _isDark ? const Color(0xFF818CF8) : AppColors.accentIndigo,
            tabs: const [
              Tab(
                icon: Icon(Icons.people_outline, size: 18),
                text: 'Users & Grants',
              ),
              Tab(
                icon: Icon(Icons.devices_outlined, size: 18),
                text: 'Devices & Tokens',
              ),
              Tab(
                icon: Icon(Icons.vpn_key_outlined, size: 18),
                text: 'Activation Requests',
              ),
              Tab(
                icon: Icon(Icons.history_outlined, size: 18),
                text: 'Audit Logs',
              ),
              Tab(
                icon: Icon(Icons.language_outlined, size: 18),
                text: 'Web Apps',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildUsersTab(),
              _buildDevicesTab(),
              _buildRequestsTab(),
              _buildAuditLogsTab(),
              _buildLinksTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUsersTab() {
    if (_userError != null) return Center(child: Text(_userError!));
    final users = _users;
    if (users == null) return const Center(child: CircularProgressIndicator());
    if (users.isEmpty) {
      return const Center(child: Text('No portal users have registered yet.'));
    }

    // ── Filter by search query ───────────────────────────────────────────────
    final q = _userQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? users
        : users.where((u) {
            return u.fullName.toLowerCase().contains(q) ||
                u.username.toLowerCase().contains(q) ||
                u.email.toLowerCase().contains(q) ||
                u.department.toLowerCase().contains(q) ||
                u.branch.toLowerCase().contains(q);
          }).toList();

    return Column(
      children: [
        // ── Search bar ────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: TextField(
            controller: _userSearchCtrl,
            onChanged: (v) => setState(() => _userQuery = v),
            style: TextStyle(fontSize: 13, color: _primaryInk),
            decoration: InputDecoration(
              hintText: 'Search users by name, username, email, department or branch…',
              hintStyle: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _userQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _userSearchCtrl.clear();
                        setState(() => _userQuery = '');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.accentIndigo, width: 1.5),
              ),
              filled: true,
              fillColor: _surfaceSunken,
            ),
          ),
        ),
        if (filtered.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                q.isEmpty ? 'No portal users found.' : 'No users match "$q".',
                style: const TextStyle(color: AppColors.inkSecondary),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, AppSpacing.scrollBottomPad),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final user = filtered[index];
                final isAdmin = user.isAdmin;
                return ListTile(
                  title: Row(
                    children: [
                      Text(
                        user.fullName,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isAdmin
                              ? AppColors.accentLedger.withValues(alpha: 0.12)
                              : Colors.grey.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isAdmin
                                ? AppColors.accentLedger.withValues(alpha: 0.4)
                                : Colors.grey.withValues(alpha: 0.4),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isAdmin
                                  ? Icons.admin_panel_settings_rounded
                                  : Icons.person_rounded,
                              size: 13,
                              color: isAdmin ? AppColors.accentLedger : (_isDark ? Colors.grey.shade400 : Colors.grey[700]),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isAdmin ? 'ADMIN' : 'USER',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isAdmin ? AppColors.accentLedger : (_isDark ? Colors.grey.shade400 : Colors.grey[700]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${user.username} · ${user.email} · ${user.department} · ${user.branch}',
                      ),
                      if (user.boundDeviceId.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.devices, size: 13, color: _secondaryInk),
                            const SizedBox(width: 4),
                            Text(
                              'Device Locked: ${user.boundDeviceId}',
                              style: TextStyle(
                                fontSize: 11,
                                color: _secondaryInk,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        user.isActive ? 'Approved' : 'Pending',
                        style: TextStyle(
                          color: user.isActive
                              ? AppColors.signalCredit
                              : AppColors.signalAmber,
                        ),
                      ),
                      Switch(
                        value: user.isActive,
                        onChanged: (v) => _setActive(user, v),
                      ),
                      const SizedBox(width: 8),
                      Text('${user.grantedLinkKeys.length} granted'),
                      PopupMenuButton<String>(
                        onSelected: (action) {
                          if (action == 'view_password') _viewPassword(user);
                          if (action == 'change_password') _changePassword(user);
                          if (action == 'change_role') _changeRole(user);
                          if (action == 'release_device_lock') _releaseDeviceLock(user);
                          if (action == 'delete_user') _deleteUser(user);
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'view_password',
                            child: Text('View Password'),
                          ),
                          const PopupMenuItem(
                            value: 'change_password',
                            child: Text('Change Password'),
                          ),
                          PopupMenuItem(
                            value: 'change_role',
                            child: Row(
                              children: [
                                Icon(
                                  isAdmin
                                      ? Icons.person_outline
                                      : Icons.admin_panel_settings_outlined,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isAdmin
                                      ? 'Demote to User'
                                      : 'Promote to Admin',
                                ),
                              ],
                            ),
                          ),
                          if (user.boundDeviceId.isNotEmpty) ...[
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'release_device_lock',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.phonelink_erase,
                                    size: 18,
                                    color: Colors.orange,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Release Device Lock',
                                    style: TextStyle(color: Colors.orange),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            value: 'delete_user',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: AppColors.signalError,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Delete User',
                                  style: TextStyle(color: AppColors.signalError),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppColors.signalError,
                          size: 20,
                        ),
                        tooltip: 'Delete User',
                        onPressed: () => _deleteUser(user),
                      ),
                    ],
                  ),
                  onTap: () => _editGrants(user),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildLinksTab() {
    if (_linkError != null) return Center(child: Text(_linkError!));
    final links = _links;
    if (links == null) return const Center(child: CircularProgressIndicator());

    // ── Filter links by search query ──────────────────────────────────────────
    final lq = _linkQuery.trim().toLowerCase();
    final filteredLinks = lq.isEmpty
        ? links
        : links.where((l) {
            return l.name.toLowerCase().contains(lq) ||
                l.tabName.toLowerCase().contains(lq) ||
                l.url.toLowerCase().contains(lq) ||
                l.key.toLowerCase().contains(lq);
          }).toList();

    return Column(
      children: [
        // ── Search bar and Add Web App button ────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _linkSearchCtrl,
                  onChanged: (v) => setState(() => _linkQuery = v),
                  style: TextStyle(fontSize: 13, color: _primaryInk),
                  decoration: InputDecoration(
                    hintText: 'Search web apps by name, tab, URL or key…',
                    hintStyle: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _linkQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: 'Clear search',
                            onPressed: () {
                              _linkSearchCtrl.clear();
                              setState(() => _linkQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: _lineBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: _lineBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.accentIndigo, width: 1.5),
                    ),
                    filled: true,
                    fillColor: _surfaceSunken,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _editLink(),
                icon: const Icon(Icons.add),
                label: const Text('Add Web App'),
              ),
            ],
          ),
        ),
        if (filteredLinks.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                lq.isEmpty
                    ? 'No web apps registered yet.'
                    : 'No web apps match "$lq".',
                style: TextStyle(color: _secondaryInk),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, AppSpacing.scrollBottomPad),
              itemCount: filteredLinks.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, index) {
                final link = filteredLinks[index];
                return ListTile(
                  leading: const Icon(Icons.language_outlined),
                  title: Text(link.name),
                  subtitle: Text('${link.tabName} · ${link.url}'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        onPressed: () => _editLink(link),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        onPressed: () => _deleteLink(link),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildDevicesTab() {
    if (_deviceError != null) return Center(child: Text(_deviceError!));
    if (_loadingDevices) {
      return const Center(child: CircularProgressIndicator());
    }
    final devices = _devices;
    if (devices == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final currentSession = ref
        .watch(portalSessionControllerProvider)
        .valueOrNull;
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

    // ── Filter devices by search query ───────────────────────────────────────
    final dq = _deviceQuery.trim().toLowerCase();
    final filteredDevices = dq.isEmpty
        ? devices
        : devices.where((d) {
            final name = (d.fullName.isNotEmpty ? d.fullName : d.username).toLowerCase();
            return name.contains(dq) ||
                d.username.toLowerCase().contains(dq) ||
                d.email.toLowerCase().contains(dq) ||
                d.deviceId.toLowerCase().contains(dq) ||
                d.machineFingerprint.toLowerCase().contains(dq);
          }).toList();

    return Column(
      children: [
        // ── Search bar ─────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: TextField(
            controller: _deviceSearchCtrl,
            onChanged: (v) => setState(() => _deviceQuery = v),
            style: TextStyle(fontSize: 13, color: _primaryInk),
            decoration: InputDecoration(
              hintText: 'Search devices by user name, username, email or device ID…',
              hintStyle: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _deviceQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _deviceSearchCtrl.clear();
                        setState(() => _deviceQuery = '');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.accentIndigo, width: 1.5),
              ),
              filled: true,
              fillColor: _surfaceSunken,
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, AppSpacing.scrollBottomPad),
            children: [
        if (currentSession != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: AppColors.accentLedger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.accentLedger.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.account_circle,
                  color: AppColors.accentLedger,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Active Session: ${currentSession.fullName} (@${currentSession.username})',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: _primaryInk,
                        ),
                      ),
                      Text(
                        'Logged-in Email: ${currentSession.email}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _secondaryInk,
                        ),
                      ),
                      Text(
                        'Department: ${currentSession.department}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _secondaryInk,
                        ),
                      ),
                      Text(
                        'Branch: ${currentSession.branch}',
                        style: TextStyle(
                          fontSize: 12,
                          color: _secondaryInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (devices.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text('No devices registered yet.'),
            ),
          )
        else
          ...filteredDevices.map((device) {
            final isActive = device.tokenStatus == 'active';
            final displayName = device.fullName.isNotEmpty
                ? device.fullName
                : (device.username.isNotEmpty
                      ? device.username
                      : 'User #${device.userId}');

            return Card(
              color: _surfacePanel,
              margin: const EdgeInsets.only(bottom: 12),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: _lineBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.signalCredit.withValues(alpha: 0.12)
                            : AppColors.signalError.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.computer,
                        color: isActive
                            ? AppColors.signalCredit
                            : AppColors.signalError,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                displayName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                  color: _primaryInk,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? (_isDark ? const Color(0xFF052E16) : Colors.green.shade50)
                                      : (_isDark ? const Color(0xFF450A0A) : Colors.red.shade50),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: isActive
                                        ? (_isDark ? const Color(0xFF166534) : Colors.green.shade200)
                                        : (_isDark ? const Color(0xFF991B1B) : Colors.red.shade200),
                                  ),
                                ),
                                child: Text(
                                  device.tokenStatus.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isActive
                                        ? (_isDark ? const Color(0xFF86EFAC) : Colors.green.shade800)
                                        : (_isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Token v${device.tokenVersion}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _mutedInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Login User: ${device.username.isNotEmpty ? device.username : "admin"} (ID: #${device.userId})',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _primaryInk,
                                ),
                              ),
                              if (device.email.isNotEmpty)
                                Text(
                                  'Email: ${device.email}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _secondaryInk,
                                  ),
                                ),
                              Text(
                                'Machine: ${device.machineFingerprint.isNotEmpty ? device.machineFingerprint : "Windows PC"}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _secondaryInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Device ID: ${device.deviceId}',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'IBM Plex Mono',
                              color: _mutedInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                device.isOtpExpired
                                    ? Icons.warning_amber_rounded
                                    : Icons.verified_user_outlined,
                                size: 14,
                                color: device.isOtpExpired
                                    ? AppColors.signalAmber
                                    : AppColors.signalCredit,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Monthly OTP: ${device.isOtpExpired ? "EXPIRED" : "Valid"} (Last: ${dateFormat.format(device.lastOtpVerifiedAt.toLocal())})',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: device.isOtpExpired
                                      ? AppColors.signalAmber
                                      : (_isDark ? const Color(0xFF86EFAC) : AppColors.signalCredit),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Registered: ${dateFormat.format(device.createdAt.toLocal())}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _primaryInk,
                        side: BorderSide(color: _lineBorder),
                      ),
                      onPressed: () => _assignDeviceUser(device),
                      icon: const Icon(Icons.person_pin_outlined, size: 16),
                      label: const Text('Assign User'),
                    ),
                    const SizedBox(width: 8),
                    if (isActive)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.signalError,
                          side: const BorderSide(color: AppColors.signalError),
                        ),
                        onPressed: () => _revokeDevice(device),
                        icon: const Icon(Icons.block, size: 16),
                        label: const Text('Revoke'),
                      )
                    else
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.signalCredit,
                          side: const BorderSide(color: AppColors.signalCredit),
                        ),
                        onPressed: () => _unlockDevice(device),
                        icon: const Icon(Icons.lock_open, size: 16),
                        label: const Text('Unlock'),
                      ),
                  ],
                ),
              ),
            );
          }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRequestsTab() {
    if (_requestError != null) return Center(child: Text(_requestError!));
    if (_loadingRequests) {
      return const Center(child: CircularProgressIndicator());
    }
    final requests = _requests;
    if (requests == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (requests.isEmpty) {
      return const Center(child: Text('No activation requests found.'));
    }

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

    // ── Filter requests by search query ──────────────────────────────────────
    final rq = _requestQuery.trim().toLowerCase();
    final filteredRequests = rq.isEmpty
        ? requests
        : requests.where((r) {
            final name = (r.fullName.isNotEmpty ? r.fullName : r.username).toLowerCase();
            return name.contains(rq) ||
                r.username.toLowerCase().contains(rq) ||
                r.email.toLowerCase().contains(rq) ||
                r.domainRequested.toLowerCase().contains(rq) ||
                r.deviceId.toLowerCase().contains(rq) ||
                r.status.toLowerCase().contains(rq);
          }).toList();

    return Column(
      children: [
        // ── Search bar ────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: TextField(
            controller: _requestSearchCtrl,
            onChanged: (v) => setState(() => _requestQuery = v),
            decoration: InputDecoration(
              hintText: 'Search requests by user, username, email, domain, device ID or status…',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _requestQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _requestSearchCtrl.clear();
                        setState(() => _requestQuery = '');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 10,
                horizontal: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _lineBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.accentIndigo, width: 1.5),
              ),
              filled: true,
              fillColor: _surfaceSunken,
            ),
          ),
        ),
        if (filteredRequests.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                rq.isEmpty
                    ? 'No activation requests found.'
                    : 'No activation requests match "$rq".',
                style: const TextStyle(color: AppColors.inkSecondary),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, AppSpacing.scrollBottomPad),
              itemCount: filteredRequests.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final req = filteredRequests[index];
        final isPending = req.status == 'pending';
        final isApproved = req.status == 'approved';

        return ListTile(
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isPending
                  ? Colors.amber.shade100
                  : (isApproved ? Colors.green.shade100 : Colors.red.shade100),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isPending
                  ? Icons.pending_actions
                  : (isApproved ? Icons.check_circle : Icons.cancel),
              color: isPending
                  ? Colors.amber.shade900
                  : (isApproved ? Colors.green.shade800 : Colors.red.shade800),
              size: 22,
            ),
          ),
          title: Row(
            children: [
              Text(
                req.fullName.isNotEmpty ? req.fullName : req.username,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isPending
                      ? Colors.amber.shade50
                      : (isApproved
                            ? Colors.green.shade50
                            : Colors.red.shade50),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  req.status.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isPending
                        ? Colors.amber.shade800
                        : (isApproved
                              ? Colors.green.shade800
                              : Colors.red.shade800),
                  ),
                ),
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  if (req.username.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.person_outline,
                          size: 14,
                          color: AppColors.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Username: ',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.inkMuted,
                          ),
                        ),
                        Text(
                          req.username,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  if (req.email.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.email_outlined,
                          size: 14,
                          color: AppColors.accentLedger,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Email: ',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.inkMuted,
                          ),
                        ),
                        SelectableText(
                          req.email,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentLedger,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Domain: ${req.domainRequested}',
                style: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                  color: AppColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Device: ${req.deviceId} · Requested: ${dateFormat.format(req.requestedAt.toLocal())}',
                style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
              ),
              if (req.rejectionReason != null &&
                  req.rejectionReason!.isNotEmpty)
                   ...[
                const SizedBox(height: 2),
                Text(
                  'Reason: ${req.rejectionReason}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.signalError,
                  ),
                ),
              ],
            ],
          ),
          trailing: isPending
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.signalError,
                      ),
                      onPressed: () => _rejectRequest(req),
                      child: const Text('Reject'),
                    ),
                    const SizedBox(width: 8),
                    GradientFilledButton(
                      onPressed: () => _approveRequest(req),
                      child: const Text('Approve'),
                    ),
                  ],
                )
              : (isApproved
                    ? const Text(
                        'Approved',
                        style: TextStyle(
                          color: AppColors.signalCredit,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : const Text(
                        'Rejected',
                        style: TextStyle(color: AppColors.signalError),
                      )),
        );
      },
    ),
  ),
      ],
    );
  }

  Widget _buildAuditLogsTab() {
    if (_auditLogError != null) return Center(child: Text(_auditLogError!));
    if (_loadingAuditLogs) {
      return const Center(child: CircularProgressIndicator());
    }
    final logs = _auditLogs;
    if (logs == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (logs.isEmpty) {
      return const Center(child: Text('No audit log entries recorded yet.'));
    }

    final filteredLogs = _selectedAuditUserId == null
        ? logs
        : logs.where((l) => l.userId == _selectedAuditUserId).toList();

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          color: _surfacePanel,
          child: Row(
            children: [
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: _surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _lineBorder),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    value: _selectedAuditUserId,
                    isDense: true,
                    icon: const Icon(
                      Icons.arrow_drop_down,
                      size: 20,
                      color: AppColors.inkSecondary,
                    ),
                    hint: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_outline,
                          size: 16,
                          color: AppColors.inkSecondary,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'All Users',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.people_outline,
                              size: 16,
                              color: AppColors.inkSecondary,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'All Users',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_users != null)
                        ..._users!.map((u) {
                          return DropdownMenuItem<int?>(
                            value: u.id,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.person_outline,
                                  size: 16,
                                  color: AppColors.inkSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${u.fullName} (@${u.username})',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                    onChanged: (val) {
                      setState(() => _selectedAuditUserId = val);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Text(
                '${filteredLogs.length} of ${logs.length} entries',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.inkSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                tooltip: 'Refresh logs',
                onPressed: () {
                  _loadAuditLogs();
                  if (_users == null) _loadUsers();
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filteredLogs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.search_off,
                        size: 40,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'No audit log entries found for this user.',
                        style: TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, AppSpacing.scrollBottomPad),
                  itemCount: filteredLogs.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final log = filteredLogs[index];
                    final event = log.eventType.toLowerCase();
                    final isError =
                        event.contains('revoked') || event.contains('rejected');
                    final isSuccess =
                        event.contains('approved') ||
                        event.contains('issued') ||
                        event.contains('registered');
                    final isOtp = event.contains('otp');
                    final badgeBg = isError
                        ? Colors.red.shade50
                        : isSuccess
                        ? Colors.green.shade50
                        : isOtp
                        ? Colors.blue.shade50
                        : event.contains('requested')
                        ? Colors.amber.shade50
                        : Colors.grey.shade100;
                    final badgeColor = isError
                        ? Colors.red.shade800
                        : isSuccess
                        ? Colors.green.shade800
                        : isOtp
                        ? Colors.blue.shade800
                        : event.contains('requested')
                        ? Colors.amber.shade900
                        : Colors.grey.shade800;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: badgeBg,
                        child: Icon(
                          isError
                              ? Icons.block
                              : isSuccess
                              ? Icons.check_circle_outline
                              : isOtp
                              ? Icons.security
                              : Icons.info_outline,
                          color: badgeColor,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        '${log.eventType.toUpperCase().replaceAll('_', ' ')} • ${log.actor}',
                      ),
                      subtitle: Text(
                        [
                          if (log.userId != null) ...[
                            () {
                              final u = _users
                                  ?.cast<AdminPortalUser?>()
                                  .firstWhere(
                                    (u) => u?.id == log.userId,
                                    orElse: () => null,
                                  );
                              return u != null
                                  ? 'User: ${u.fullName} (@${u.username} · #${log.userId})'
                                  : 'User ID: #${log.userId}';
                            }(),
                          ],
                          if (log.deviceId?.isNotEmpty == true)
                            'Device: ${log.deviceId}',
                          if (log.metadata.isNotEmpty)
                            'Details: ${log.metadata}',
                          dateFormat.format(log.createdAt.toLocal()),
                        ].join('\n'),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _GrantsDialog extends ConsumerStatefulWidget {
  final AdminPortalUser user;
  final List<AdminPortalLink>? initialLinks;
  const _GrantsDialog({required this.user, this.initialLinks});

  @override
  ConsumerState<_GrantsDialog> createState() => _GrantsDialogState();
}

class _GrantsDialogState extends ConsumerState<_GrantsDialog> {
  late final Set<String> _selected = widget.user.grantedLinkKeys.toSet();
  List<PortalCatalogEntry>? _entries;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialLinks != null) {
      _entries = _toCatalogEntries(widget.initialLinks!);
    } else {
      _loadCatalog();
    }
  }

  List<PortalCatalogEntry> _toCatalogEntries(List<AdminPortalLink> links) {
    final entries = [
      for (final link in links)
        if (link.isActive || _selected.contains(link.key))
          PortalCatalogEntry(
            key: link.key,
            tabName: link.tabName.trim().isNotEmpty ? link.tabName.trim() : 'Other',
            label: link.name,
          ),
    ];
    return entries.isNotEmpty ? entries : kPortalLinkCatalog;
  }

  Future<void> _loadCatalog() async {
    setState(() => _loading = true);
    final result = await ref.read(portalAdminRepositoryProvider).listLinks();
    if (!mounted) return;
    setState(() {
      _loading = false;
      final links = result.valueOrNull;
      _entries = links != null ? _toCatalogEntries(links) : kPortalLinkCatalog;
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _entries ?? kPortalLinkCatalog;
    final byTab = <String, List<PortalCatalogEntry>>{};
    for (final entry in catalog) {
      byTab.putIfAbsent(entry.tabName, () => []).add(entry);
    }

    return AlertDialog(
      title: Text('Grant Access — ${widget.user.fullName}'),
      content: SizedBox(
        width: 720,
        height: 480,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final tab in byTab.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(
                    tab.key,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                const Divider(height: 1),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    for (final entry in tab.value)
                      SizedBox(
                        width: 210,
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          visualDensity: VisualDensity.compact,
                          title: Text(
                            entry.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                          value: _selected.contains(entry.key),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(entry.key);
                            } else {
                              _selected.remove(entry.key);
                            }
                          }),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        GradientFilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  final AdminPortalUser user;
  const _ChangePasswordDialog({required this.user});

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Change Password — ${widget.user.fullName}'),
      content: SizedBox(
        width: 320,
        child: TextField(
          controller: _controller,
          obscureText: _obscure,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'New Password',
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        GradientFilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _InstallerPasswordDialog extends ConsumerStatefulWidget {
  const _InstallerPasswordDialog();

  @override
  ConsumerState<_InstallerPasswordDialog> createState() =>
      _InstallerPasswordDialogState();
}

class _InstallerPasswordDialogState
    extends ConsumerState<_InstallerPasswordDialog> {
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isLoadingCurrent = true;
  String? _currentPassword;
  String? _loadError;
  bool _revealCurrent = false;
  bool _revealNew = false;
  bool _isSaving = false;
  String? _saveError;
  Map<String, dynamic>? _activeOtp;
  bool _isLoadingOtp = false;

  bool _isLoadingEmail = true;
  String? _currentInstallerEmail;
  String? _emailLoadError;
  bool _isSavingEmail = false;
  String? _emailSaveError;
  bool _isEditingEmail = false;

  @override
  void initState() {
    super.initState();
    _fetchCurrentPassword();
    _fetchActiveOtp();
    _fetchInstallerEmail();
  }

  @override
  void dispose() {
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _fetchInstallerEmail() async {
    setState(() {
      _isLoadingEmail = true;
      _emailLoadError = null;
    });
    final res = await ref
        .read(portalAdminRepositoryProvider)
        .getInstallerAdminEmail();
    if (!mounted) return;
    setState(() {
      _isLoadingEmail = false;
      _currentInstallerEmail = res.valueOrNull;
      _emailLoadError = res.errorOrNull?.message;
      if (_currentInstallerEmail != null && _emailController.text.isEmpty) {
        _emailController.text = _currentInstallerEmail!;
      }
    });
  }

  Future<void> _updateInstallerEmail() async {
    final newEmail = _emailController.text.trim();
    if (newEmail.isEmpty || !newEmail.contains('@') || !newEmail.contains('.')) {
      setState(() => _emailSaveError = 'Please enter a valid email address.');
      return;
    }

    setState(() {
      _isSavingEmail = true;
      _emailSaveError = null;
    });

    final res = await ref
        .read(portalAdminRepositoryProvider)
        .setInstallerAdminEmail(newEmail);

    if (!mounted) return;
    setState(() => _isSavingEmail = false);

    if (res.isSuccess) {
      setState(() {
        _currentInstallerEmail = newEmail;
        _isEditingEmail = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Installer OTP recipient email updated successfully.'),
          backgroundColor: AppColors.signalCredit,
        ),
      );
    } else {
      setState(() {
        _emailSaveError =
            res.errorOrNull?.message ?? 'Failed to update installer email.';
      });
    }
  }

  Future<void> _fetchCurrentPassword() async {
    setState(() {
      _isLoadingCurrent = true;
      _loadError = null;
    });
    final res = await ref
        .read(portalAdminRepositoryProvider)
        .getInstallerPassword();
    if (!mounted) return;
    setState(() {
      _isLoadingCurrent = false;
      _currentPassword = res.valueOrNull;
      _loadError = res.errorOrNull?.message;
    });
  }

  Future<void> _fetchActiveOtp() async {
    setState(() => _isLoadingOtp = true);
    final res = await ref
        .read(portalAdminRepositoryProvider)
        .getActiveInstallerOtp();
    if (!mounted) return;
    setState(() {
      _isLoadingOtp = false;
      _activeOtp = res.valueOrNull;
    });
  }

  Future<void> _updatePassword() async {
    final newPass = _newPasswordController.text.trim();
    final confirmPass = _confirmPasswordController.text.trim();

    if (newPass.isEmpty) {
      setState(() => _saveError = 'Please enter a new installer password.');
      return;
    }
    if (newPass.length < 6) {
      setState(() => _saveError = 'Password must be at least 6 characters.');
      return;
    }
    if (newPass != confirmPass) {
      setState(
        () => _saveError = 'New password and confirmation do not match.',
      );
      return;
    }

    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final res = await ref
        .read(portalAdminRepositoryProvider)
        .setInstallerPassword(newPass);

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.isSuccess) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Installation password updated successfully.'),
          backgroundColor: AppColors.signalCredit,
        ),
      );
    } else {
      setState(() {
        _saveError =
            res.errorOrNull?.message ?? 'Failed to update installer password.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.key_rounded, color: AppColors.accentLedger, size: 22),
          SizedBox(width: 10),
          Text('Windows Installer Security & OTP'),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Colors.amber.shade900,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This dialog controls Step 1 setup verification OTP delivery and Step 2 installation password for ARMSS_Gateway_Setup.exe.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.amber.shade900,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_activeOtp != null &&
                  _activeOtp!['has_active_otp'] == true) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.mark_email_read_outlined,
                        size: 28,
                        color: Colors.blue.shade800,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LIVE SETUP OTP (STEP 1)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.blue.shade800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _activeOtp!['otp_code'] as String? ?? '',
                              style: TextStyle(
                                fontFamily: 'IBM Plex Mono',
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 4,
                                color: Colors.blue.shade900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        tooltip: 'Copy OTP',
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text: _activeOtp!['otp_code'] as String? ?? '',
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('OTP copied to clipboard!'),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        icon: _isLoadingOtp
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh, size: 18),
                        tooltip: 'Refresh OTP',
                        onPressed: _fetchActiveOtp,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Installer OTP Recipient Email:',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  if (!_isLoadingEmail && !_isEditingEmail)
                    InkWell(
                      onTap: () {
                        setState(() {
                          _isEditingEmail = true;
                          _emailController.text = _currentInstallerEmail ?? '';
                          _emailSaveError = null;
                        });
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.edit_outlined, size: 14, color: AppColors.accentLedger),
                            SizedBox(width: 4),
                            Text(
                              'Change',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.accentLedger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Step 1 installer setup OTP codes are sent to this email via Bird API.',
                style: TextStyle(fontSize: 11, color: AppColors.inkSecondary),
              ),
              const SizedBox(height: 8),
              if (!_isEditingEmail) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSunken,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.lineHairline),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.mark_email_unread_outlined, size: 18, color: AppColors.accentLedger),
                      const SizedBox(width: 10),
                      if (_isLoadingEmail)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else if (_emailLoadError != null)
                        Expanded(
                          child: Text(
                            _emailLoadError!,
                            style: const TextStyle(fontSize: 12, color: AppColors.signalError),
                          ),
                        )
                      else
                        Expanded(
                          child: SelectableText(
                            _currentInstallerEmail ?? 'Not configured (fallback to .env)',
                            style: const TextStyle(
                              fontFamily: 'IBM Plex Mono',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Installer Admin Email',
                          hintText: 'e.g. admin@arminfo.in',
                          isDense: true,
                          prefixIcon: Icon(Icons.mail_outline, size: 18),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentLedger,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                      ),
                      onPressed: _isSavingEmail ? null : _updateInstallerEmail,
                      child: _isSavingEmail
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Save', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Cancel',
                      onPressed: _isSavingEmail ? null : () => setState(() => _isEditingEmail = false),
                    ),
                  ],
                ),
                if (_emailSaveError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _emailSaveError!,
                    style: const TextStyle(fontSize: 12, color: AppColors.signalError),
                  ),
                ],
              ],
              const SizedBox(height: 20),
              const Divider(height: 1),
              const SizedBox(height: 16),
              const Text(
                'Current Installer Password:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.lineHairline),
                ),
                child: Row(
                  children: [
                    if (_isLoadingCurrent)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (_loadError != null)
                      Expanded(
                        child: Text(
                          _loadError!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.signalError,
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          _revealCurrent
                              ? (_currentPassword ?? 'Not configured')
                              : '••••••••••••••••',
                          style: const TextStyle(
                            fontFamily: 'IBM Plex Mono',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    IconButton(
                      icon: Icon(
                        _revealCurrent
                            ? Icons.visibility_off
                            : Icons.visibility,
                        size: 18,
                        color: AppColors.inkSecondary,
                      ),
                      tooltip: _revealCurrent
                          ? 'Hide password'
                          : 'Show password',
                      onPressed: () =>
                          setState(() => _revealCurrent = !_revealCurrent),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Divider(height: 1),
              const SizedBox(height: 16),
              const Text(
                'Set New Installer Password:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _newPasswordController,
                obscureText: !_revealNew,
                decoration: InputDecoration(
                  labelText: 'New Password',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _revealNew ? Icons.visibility_off : Icons.visibility,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _revealNew = !_revealNew),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirmPasswordController,
                obscureText: !_revealNew,
                decoration: const InputDecoration(
                  labelText: 'Confirm New Password',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (_saveError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _saveError!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.signalError,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        GradientFilledButton(
          onPressed: _isSaving ? null : _updatePassword,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Update Password'),
        ),
      ],
    );
  }
}
