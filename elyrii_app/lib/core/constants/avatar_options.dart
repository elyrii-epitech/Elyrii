class AvatarOption {
  final String id;
  final String? url;
  final bool isMascot;
  const AvatarOption({required this.id, this.url, this.isMascot = false});
  static const AvatarOption mascot = AvatarOption(
    id: '__mascotte__',
    isMascot: true,
  );
}

const String kMascotAvatarId = '__mascotte__';

const List<AvatarOption> kAvatarOptions = [
  AvatarOption.mascot,
  AvatarOption(
    id: 'calmlotus',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=calmlotus&radius=50',
  ),
  AvatarOption(
    id: 'softbreeze',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=softbreeze&radius=50',
  ),
  AvatarOption(
    id: 'gentlesun',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=gentlesun&radius=50',
  ),
  AvatarOption(
    id: 'peacedove',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=peacedove&radius=50',
  ),
  AvatarOption(
    id: 'warmharbor',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=warmharbor&radius=50',
  ),
  AvatarOption(
    id: 'quietsky',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=quietsky&radius=50',
  ),
  AvatarOption(
    id: 'kindfern',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=kindfern&radius=50',
  ),
  AvatarOption(
    id: 'mellowbloom',
    url: 'https://api.dicebear.com/9.x/thumbs/png?seed=mellowbloom&radius=50',
  ),
];

bool isMascotAvatar(String? pfp) {
  if (pfp == null || pfp.isEmpty) return true;
  return pfp == kMascotAvatarId;
}

bool isLocalAvatarPath(String pfp) {
  return pfp.startsWith('/') ||
      pfp.startsWith('file://') ||
      pfp.startsWith('data:image/');
}

String localAvatarFilePath(String pfp) {
  if (pfp.startsWith('file://')) {
    return Uri.parse(pfp).toFilePath();
  }
  return pfp;
}

const String kAvatarPickerCancelled = '__avatar_picker_cancelled__';

String avatarIdFromPfp(String? pfp) {
  if (isMascotAvatar(pfp)) return kMascotAvatarId;
  for (final option in kAvatarOptions) {
    if (option.url == pfp) return option.id;
  }
  return '__custom__';
}
