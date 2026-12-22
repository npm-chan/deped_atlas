import 'package:flutter/material.dart';
import '../../../../core/components/user_avatar_widget.dart';
import '../../domain/chat_models.dart';

/// Messenger-style circular avatar with optional Active Now green dot,
/// accurate role coloring, and group icon styling.
class ChatAvatar extends StatelessWidget {
  final String name;
  final String role;
  final bool isGroup;
  final double size;
  final String? imageSource;
  final bool isOnline;
  final bool showOnlineDot;

  const ChatAvatar({
    super.key,
    required this.name,
    this.role = 'student',
    this.isGroup = false,
    this.size = 44,
    this.imageSource,
    this.isOnline = false,
    this.showOnlineDot = true,
  });

  factory ChatAvatar.fromUser(
    ChatUser user, {
    Key? key,
    double size = 44,
    bool showOnlineDot = true,
  }) {
    return ChatAvatar(
      key: key,
      name: user.fullName,
      role: user.role,
      isGroup: false,
      size: size,
      imageSource: user.profileImage,
      isOnline: user.isOnline,
      showOnlineDot: showOnlineDot,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';

    final Color bgColor;
    final Color textColor;
    final Color borderColor;

    if (isGroup) {
      bgColor = isDark ? const Color(0xFF1E3A5F) : const Color(0xFFE0F2FE);
      textColor = isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1);
      borderColor = isDark ? const Color(0xFF0284C7) : const Color(0xFFBAE6FD);
    } else if (role == 'super_admin') {
      bgColor = isDark ? const Color(0xFF4C1D95) : const Color(0xFF5B21B6);
      textColor = Colors.white;
      borderColor = isDark ? const Color(0xFF8B5CF6) : const Color(0xFF7C3AED);
    } else if (role == 'admin') {
      bgColor = isDark ? const Color(0xFF1E3A8A) : const Color(0xFF1E293B);
      textColor = Colors.white;
      borderColor = isDark ? const Color(0xFF3B82F6) : const Color(0xFF334155);
    } else if (role == 'teacher') {
      bgColor = isDark ? const Color(0xFF115E59) : const Color(0xFF0F766E);
      textColor = Colors.white;
      borderColor = isDark ? const Color(0xFF14B8A6) : const Color(0xFF0D9488);
    } else {
      bgColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
      textColor = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
      borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    }

    Widget baseAvatar;
    if (!isGroup && imageSource != null && imageSource!.isNotEmpty) {
      baseAvatar = UserAvatarWidget(
        imageSource: imageSource,
        fallbackInitial: initial,
        size: size,
        backgroundColor: bgColor,
        textColor: textColor,
      );
    } else {
      baseAvatar = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bgColor,
          border: Border.all(
            color: borderColor.withValues(alpha: 0.75),
            width: 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: isGroup
            ? Icon(Icons.groups_rounded, color: textColor, size: size * 0.5)
            : Text(
                initial,
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w700,
                  fontSize: size * 0.40,
                ),
              ),
      );
    }

    if (!showOnlineDot || !isOnline || isGroup) {
      return baseAvatar;
    }

    final dotSize = (size * 0.28).clamp(9.0, 14.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          baseAvatar,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: dotSize,
              height: dotSize,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Consistent institutional role badge chip.
class ChatRoleBadge extends StatelessWidget {
  final String role;
  final bool compact;

  const ChatRoleBadge({
    super.key,
    required this.role,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final String label;
    final Color fg;
    final Color bg;

    switch (role) {
      case 'super_admin':
        label = 'Super Admin';
        fg = isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9);
        bg = fg.withValues(alpha: 0.14);
        break;
      case 'admin':
        label = 'Administrator';
        fg = isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
        bg = fg.withValues(alpha: 0.12);
        break;
      case 'teacher':
        label = 'Teacher';
        fg = isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E);
        bg = fg.withValues(alpha: 0.12);
        break;
      default:
        label = 'Student';
        fg = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
        bg = fg.withValues(alpha: 0.12);
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: fg.withValues(alpha: 0.3), width: 0.7),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
