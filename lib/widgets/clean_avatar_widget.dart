import 'package:flutter/material.dart';
import '../models/google_account.dart';

/// Clean, reusable avatar widget that provides consistent circular styling
/// without cards, borders, or overlapping issues
class CleanAvatar extends StatelessWidget {
  final GoogleAccount? account;
  final double radius;
  final Color? backgroundColor;
  final Color? textColor;
  final double? fontSize;
  final VoidCallback? onTap;
  final bool showBorder;
  final Color? borderColor;
  final double borderWidth;
  final Widget? fallbackIcon;
  /// Asset path for image when account is null (e.g. app logo for "All accounts").
  final String? fallbackImageAsset;

  const CleanAvatar({
    super.key,
    this.account,
    this.radius = 20,
    this.backgroundColor,
    this.textColor,
    this.fontSize,
    this.onTap,
    this.showBorder = false,
    this.borderColor,
    this.borderWidth = 1.0,
    this.fallbackIcon,
    this.fallbackImageAsset,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBackgroundColor = backgroundColor ?? 
        (account?.photoUrl.isNotEmpty == true ? Colors.transparent : Colors.grey.shade200);
    
    final effectiveTextColor = textColor ?? Colors.grey.shade700;
    final effectiveFontSize = fontSize ?? (radius * 0.6);

    ImageProvider? backgroundImage;
    Widget? child;
    if (account?.photoUrl.isNotEmpty == true) {
      backgroundImage = NetworkImage(account!.photoUrl);
    } else if (account == null && fallbackImageAsset != null) {
      backgroundImage = AssetImage(fallbackImageAsset!);
    } else {
      child = _buildFallbackContent(effectiveTextColor, effectiveFontSize);
    }

    Widget avatar = CircleAvatar(
      radius: radius,
      backgroundColor: backgroundImage != null ? Colors.transparent : effectiveBackgroundColor,
      backgroundImage: backgroundImage,
      child: child,
    );

    // Add border if requested
    if (showBorder) {
      avatar = Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor ?? Theme.of(context).primaryColor,
            width: borderWidth,
          ),
        ),
        child: avatar,
      );
    }

    // Wrap with GestureDetector if onTap is provided
    if (onTap != null) {
      avatar = GestureDetector(
        onTap: onTap,
        child: avatar,
      );
    }

    return avatar;
  }

  Widget _buildFallbackContent(Color textColor, double fontSize) {
    if (fallbackIcon != null) {
      return fallbackIcon!;
    }

    if (account?.displayName.isNotEmpty == true) {
      return Text(
        account!.displayName[0].toUpperCase(),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      );
    }

    if (account?.email.isNotEmpty == true) {
      return Text(
        account!.email[0].toUpperCase(),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      );
    }

    return Icon(
      Icons.person,
      size: fontSize,
      color: textColor,
    );
  }
}

/// Clean avatar with label below it
class CleanAvatarWithLabel extends StatelessWidget {
  final GoogleAccount? account;
  final double radius;
  final String? label;
  final TextStyle? labelStyle;
  final Color? backgroundColor;
  final Color? textColor;
  final double? fontSize;
  final VoidCallback? onTap;
  final bool showBorder;
  final Color? borderColor;
  final double borderWidth;
  final Widget? fallbackIcon;
  final String? fallbackImageAsset;
  final double spacing;
  final int maxLines;
  final TextOverflow overflow;

  const CleanAvatarWithLabel({
    super.key,
    this.account,
    this.radius = 20,
    this.label,
    this.labelStyle,
    this.backgroundColor,
    this.textColor,
    this.fontSize,
    this.onTap,
    this.showBorder = false,
    this.borderColor,
    this.borderWidth = 1.0,
    this.fallbackIcon,
    this.fallbackImageAsset,
    this.spacing = 8.0,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CleanAvatar(
          account: account,
          radius: radius,
          backgroundColor: backgroundColor,
          textColor: textColor,
          fontSize: fontSize,
          onTap: onTap,
          showBorder: showBorder,
          borderColor: borderColor,
          borderWidth: borderWidth,
          fallbackIcon: fallbackIcon,
          fallbackImageAsset: fallbackImageAsset,
        ),
        if (label != null) ...[
          SizedBox(height: spacing),
          Text(
            label!,
            style: labelStyle ?? TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade700,
            ),
            textAlign: TextAlign.center,
            maxLines: maxLines,
            overflow: overflow,
          ),
        ],
      ],
    );
  }
}

/// Clean avatar row for multiple accounts
class CleanAvatarRow extends StatelessWidget {
  final List<GoogleAccount> accounts;
  final double radius;
  final double spacing;
  final String? selectedEmail;
  final Set<String>? selectedEmails; // Optional multi-select support
  final ValueChanged<String?>? onAccountSelected;
  final bool showLabels;
  final Color? selectedBorderColor;
  final double selectedBorderWidth;

  const CleanAvatarRow({
    super.key,
    required this.accounts,
    this.radius = 20,
    this.spacing = 8.0,
    this.selectedEmail,
    this.selectedEmails,
    this.onAccountSelected,
    this.showLabels = true,
    this.selectedBorderColor,
    this.selectedBorderWidth = 2.0,
  });

  @override
  Widget build(BuildContext context) {
    final multiSelected = selectedEmails ?? const <String>{};
    return Row(
      children: [
        // "All" option
        CleanAvatarWithLabel(
          account: null,
          radius: radius,
          label: 'All',
          onTap: () => onAccountSelected?.call(null),
          showBorder: (selectedEmails != null) ? (multiSelected.isEmpty) : (selectedEmail == null),
          borderColor: selectedBorderColor ?? Theme.of(context).primaryColor,
          borderWidth: ((selectedEmails != null) ? multiSelected.isEmpty : selectedEmail == null) ? selectedBorderWidth : 1.0,
          fallbackImageAsset: 'assets/ogo.png',
        ),
        SizedBox(width: spacing),
        // Individual account avatars
        ...accounts.map((account) {
          final isSelected = (selectedEmails != null) ? multiSelected.contains(account.email) : (selectedEmail == account.email);
          return Padding(
            padding: EdgeInsets.only(right: spacing),
            child: CleanAvatarWithLabel(
              account: account,
              radius: radius,
              label: showLabels ? account.displayName.isNotEmpty 
                  ? account.displayName 
                  : account.email.split('@')[0] : null,
              onTap: () => onAccountSelected?.call(account.email),
              showBorder: isSelected,
              borderColor: selectedBorderColor ?? Theme.of(context).primaryColor,
              borderWidth: isSelected ? selectedBorderWidth : 1.0,
            ),
          );
        }),
      ],
    );
  }
}
