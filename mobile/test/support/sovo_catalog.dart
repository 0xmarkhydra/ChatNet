import 'package:flutter/material.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/sovo/sovo.dart';

/// Every Sovo component in its main states, for golden tests and for
/// eyeballing the set in one place.
class SovoCatalog extends StatelessWidget {
  const SovoCatalog({super.key});

  @override
  Widget build(BuildContext context) {
    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: SovoSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: SovoText.meta(context)),
          const SizedBox(height: SovoSpace.s2),
          child,
        ],
      ),
    );
    return ColoredBox(
      color: context.sovo.bg,
      child: Padding(
        padding: const EdgeInsets.all(SovoSpace.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            section(
              'Buttons',
              Wrap(
                spacing: SovoSpace.s2,
                runSpacing: SovoSpace.s2,
                children: [
                  SovoButton(label: 'Đăng', onPressed: () {}),
                  SovoButton(
                    label: 'Nhắn tin',
                    icon: LucideIcons.messageCircle,
                    variant: SovoButtonVariant.secondary,
                    onPressed: () {},
                  ),
                  SovoButton(
                    label: 'Xem tất cả',
                    variant: SovoButtonVariant.ghost,
                    onPressed: () {},
                  ),
                  SovoButton(
                    label: 'Xoá',
                    variant: SovoButtonVariant.danger,
                    size: SovoButtonSize.small,
                    onPressed: () {},
                  ),
                  const SovoButton(label: 'Đã tắt', onPressed: null),
                  SovoButton(
                    label: 'Đang gửi',
                    loading: true,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
            section(
              'Chips',
              Wrap(
                spacing: SovoSpace.s2,
                children: [
                  SovoChip(
                    label: 'Tất cả',
                    count: 2,
                    selected: true,
                    onSelected: (_) {},
                  ),
                  SovoChip(label: 'Chưa đọc', count: 1, onSelected: (_) {}),
                  SovoChip(
                    label: 'Gần đây',
                    icon: LucideIcons.mapPin,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
            section(
              'Card with list rows',
              SovoCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    SovoListRow(
                      title: 'Linh Nguyễn',
                      subtitle: 'Hẹn gặp ở Hội An nhé!',
                      leading: CircleAvatar(
                        backgroundColor: context.sovo.primarySoft,
                        child: Text(
                          'LN',
                          style: SovoText.labelStyle(
                            context,
                          ).copyWith(color: context.sovo.onPrimarySoft),
                        ),
                      ),
                      trailing: Text('09:41', style: SovoText.meta(context)),
                      onTap: () {},
                    ),
                    Divider(height: 1, color: context.sovo.line),
                    SovoListRow(
                      title: 'Thông báo',
                      leading: AppIcon(
                        LucideIcons.bell,
                        color: context.sovo.accent,
                      ),
                      trailing: AppIcon(
                        LucideIcons.chevronRight,
                        color: context.sovo.text3,
                      ),
                      dense: true,
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
            section(
              'Sheet',
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.sovo.surface,
                  borderRadius: SovoRadius.sheet,
                ),
                child: Padding(
                  padding: const EdgeInsets.only(top: SovoSpace.s4),
                  child: SovoSheet(
                    title: 'Thêm điểm dừng',
                    child: Text(
                      'Chọn địa điểm và giờ đến.',
                      style: SovoText.secondary(context),
                    ),
                  ),
                ),
              ),
            ),
            section(
              'Empty state',
              SovoCard(
                child: SovoEmptyState(
                  icon: LucideIcons.sparkles,
                  title: 'Chưa có Tin nổi bật',
                  message: 'Ghim tin hay nhất lên hồ sơ để bạn bè xem lại.',
                  actionLabel: 'Thêm tin',
                  onAction: () {},
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
