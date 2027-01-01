part of '../../../../profile_screen.dart';

/// The profile editor.
extension _ProfileEditor on _ProfileScreenState {
  Widget _settingIcon(IconData icon, Color color) =>
      SovoIconTile(icon, color: color);

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: SovoSectionTitle(text),
  );

  Widget _editorField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    Key? fieldKey,
    int maxLength = 100,
    String? prefix,
    String? helper,
    bool counter = false,
    bool autocorrect = true,
    double? designHeight,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final styled = designHeight != null;
    OutlineInputBorder fieldBorder(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: _settingsMuted(context),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: fieldKey,
            controller: controller,
            enabled: !saving,
            maxLength: maxLength,
            autocorrect: autocorrect,
            onChanged: (_) => _rebuild(() {}),
            decoration: InputDecoration(
              hintText: hint,
              constraints: designHeight == null
                  ? null
                  : BoxConstraints(minHeight: designHeight),
              filled: styled ? true : null,
              fillColor: styled ? scheme.surfaceContainerLow : null,
              enabledBorder: styled ? fieldBorder(scheme.outlineVariant) : null,
              focusedBorder: styled ? fieldBorder(scheme.primary) : null,
              prefixText: prefix,
              counterText: counter ? null : '',
              prefixIcon: AppIcon(icon, size: 20, color: context.sovo.text2),
              helperText: helper,
              helperStyle: TextStyle(
                color: _settingsMuted(context),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorGroup(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
    decoration: BoxDecoration(
      color: _settingsSurface(context),
      border: Border.all(color: _settingsLine(context)),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: _settingsInk(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _editorBody({
    required String? coverUrl,
    required String? avatarUrl,
    required String displayName,
    required String username,
    required bool changed,
  }) {
    final valid =
        !saving &&
        changed &&
        displayNameController.text.trim().isNotEmpty &&
        RegExp(
          r'^[a-z0-9][a-z0-9_.-]{1,30}[a-z0-9]$',
        ).hasMatch(usernameController.text.trim().toLowerCase());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Cover and avatar live here only; the profile page itself stays clean.
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: SizedBox(
            height: 190,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  bottom: 38,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF2563EB), Color(0xFF7C4DEB)],
                      ),
                    ),
                    child: coverUrl == null
                        ? null
                        : FeedAttachmentImage(
                            attachment: {'url': coverUrl},
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('profile-cover-edit'),
                    onPressed: saving ? null : () => _updateImage('cover'),
                    icon: const AppIcon(LucideIcons.camera, size: 17),
                    label: Text(tr(context, 'profile.changeCover')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: Colors.white.withValues(alpha: .92),
                      foregroundColor: SovoColors.light.text,
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  bottom: 0,
                  child: GestureDetector(
                    key: const ValueKey('profile-avatar-edit'),
                    onTap: saving ? null : () => _updateImage('avatar'),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: UserAvatar(
                            name: displayName,
                            username: username,
                            size: 78,
                            imageUrl: avatarUrl,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: 2,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: context.sovo.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const AppIcon(
                              LucideIcons.camera,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _editorGroup(tr(context, 'editor.general'), [
          _editorField(
            label: tr(context, 'editor.displayName'),
            controller: displayNameController,
            hint: tr(context, 'editor.displayNameHint'),
            icon: LucideIcons.idCard,
            fieldKey: const ValueKey('profile-display-name'),
            designHeight: 56,
          ),
          _editorField(
            label: tr(context, 'editor.username'),
            controller: usernameController,
            hint: tr(context, 'editor.usernameHint'),
            icon: LucideIcons.atSign,
            maxLength: 32,
            autocorrect: false,
            helper: tr(context, 'editor.usernameRule'),
          ),
          _editorField(
            label: tr(context, 'editor.bio'),
            controller: bioController,
            hint: tr(context, 'editor.bioHint'),
            icon: LucideIcons.notebook,
            fieldKey: const ValueKey('profile-bio'),
            designHeight: 74,
            maxLength: 160,
            counter: true,
          ),
        ]),
        _editorGroup(tr(context, 'editor.places'), [
          _editorField(
            label: tr(context, 'editor.city'),
            controller: cityController,
            hint: tr(context, 'editor.cityHint'),
            icon: LucideIcons.mapPin,
            fieldKey: const ValueKey('profile-city'),
          ),
          _editorField(
            label: tr(context, 'editor.work'),
            controller: workplaceController,
            hint: tr(context, 'editor.work'),
            icon: LucideIcons.briefcaseBusiness,
            fieldKey: const ValueKey('profile-workplace'),
          ),
          _editorField(
            label: tr(context, 'editor.school'),
            controller: schoolController,
            hint: tr(context, 'editor.school'),
            icon: LucideIcons.graduationCap,
            fieldKey: const ValueKey('profile-school'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: saving ? null : _back,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(tr(context, 'editor.cancel')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: valid ? _saveProfile : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(
                    tr(context, saving ? 'common.saving' : 'editor.save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
    child: SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space3),
      child: child,
    ),
  );
}
