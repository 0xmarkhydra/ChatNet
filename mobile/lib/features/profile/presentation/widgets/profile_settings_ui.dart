part of '../../../../profile_screen.dart';

class _AppearanceSetting extends StatelessWidget {
  const _AppearanceSetting({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'profile.appearance'),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: socoNavy,
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<bool>(
          valueListenable: darkModeNotifier,
          builder: (context, dark, _) => SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: _AppearanceLabel(
                  icon: LucideIcons.sun,
                  text: tr(context, 'profile.appearanceLight'),
                ),
              ),
              ButtonSegment(
                value: true,
                label: _AppearanceLabel(
                  icon: LucideIcons.moon,
                  text: tr(context, 'profile.appearanceDark'),
                ),
              ),
            ],
            selected: {dark},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => onChanged(selection.single),
            style: SegmentedButton.styleFrom(
              minimumSize: const Size(0, 60),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              selectedBackgroundColor: socoBlue,
              selectedForegroundColor: Colors.white,
              foregroundColor: socoNavy,
              side: const BorderSide(color: Color(0xFFEDF1F7)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _AppearanceLabel extends StatelessWidget {
  const _AppearanceLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppIcon(icon, size: 18),
      const SizedBox(height: 4),
      Text(text, textAlign: TextAlign.center),
    ],
  );
}

/// Stateless building blocks of the settings and profile editor lists.
mixin _ProfileSettingsUi on ConsumerState<ProfileScreen> {
  bool _matchesSetting(String label) =>
      label.toLowerCase().contains(widget.query.trim().toLowerCase());

  Widget _settingRow({
    Key? key,
    required IconData icon,
    required Color color,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) => InkWell(
    key: key,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            _settingIcon(icon, color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: socoNavy,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 12, color: socoMuted),
                    ),
                ],
              ),
            ),
            if (trailing != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
                child: trailing,
              )
            else
              const AppIcon(LucideIcons.chevronRight, color: socoMuted),
          ],
        ),
      ),
    ),
  );

  Widget _valueTrailing(String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: socoBlue,
          ),
        ),
      ),
      const AppIcon(LucideIcons.chevronRight, color: socoMuted),
    ],
  );

  Widget _group(String title, List<Widget> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(title),
        Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFEDF1F7)),
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      indent: 62,
                      color: Color(0xFFEDF1F7),
                    ),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _settingIcon(IconData icon, Color color) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(11),
    ),
    child: AppIcon(icon, size: 19, color: color),
  );

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: socoMuted,
          fontSize: 11,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _editorGroup(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFEDF1F7)),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: socoNavy,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _card(Widget child) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFEDF1F7)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
