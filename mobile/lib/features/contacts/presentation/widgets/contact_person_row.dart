part of '../../../../contacts_screen.dart';

// One person in the contacts, requests and suggestions lists.
class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.person,
    required this.fetchProfileImage,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.secondaryLabel,
    this.onSecondary,
    this.onProfile,
  });

  final Json person;
  final bool fetchProfileImage;
  final bool busy;
  final String label;
  final VoidCallback? onTap;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onProfile,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFEDF0F2))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                UserAvatar(
                  name:
                      person['displayName']?.toString() ??
                      person['username']?.toString() ??
                      '',
                  username: person['username']?.toString(),
                  size: 40,
                  online: person['online'] == true,
                  fetchProfileImage: fetchProfileImage,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        person['displayName']?.toString().isNotEmpty == true
                            ? person['displayName'].toString()
                            : '@${person['username']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: socoNavy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '@${person['username']} · ${busy
                            ? 'Đang xử lý...'
                            : label == 'Chấp nhận'
                            ? 'Muốn kết bạn với bạn'
                            : label == 'Hủy lời mời'
                            ? 'Đang chờ chấp nhận'
                            : person['online'] == true
                            ? 'Đang hoạt động'
                            : 'Ngoại tuyến'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (secondaryLabel == null)
                  TextButton(
                    style: _contactActionStyle(
                      secondary: label == 'Hủy lời mời',
                    ),
                    onPressed: busy ? null : onTap,
                    child: busy
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(label, style: const TextStyle(fontSize: 12)),
                              if (label == 'Nhắn tin') ...[
                                const SizedBox(width: 3),
                                const AppIcon(
                                  LucideIcons.chevronRight,
                                  size: 19,
                                ),
                              ],
                            ],
                          ),
                  ),
              ],
            ),
            if (secondaryLabel != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(52, 4, 0, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        style: _contactActionStyle(secondary: true),
                        onPressed: busy ? null : onSecondary,
                        child: Text(secondaryLabel!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        style: _contactActionStyle(),
                        onPressed: busy ? null : onTap,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(label, style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

ButtonStyle _contactActionStyle({bool secondary = false}) =>
    TextButton.styleFrom(
      backgroundColor: secondary
          ? const Color(0xFFF2F4F8)
          : const Color(0xFFEDF3FF),
      foregroundColor: secondary ? socoMuted : socoBlue,
      minimumSize: const Size(0, 30),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
