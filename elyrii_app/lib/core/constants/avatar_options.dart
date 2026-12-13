class AvatarOption {
  final String id;
  final String label;
  const AvatarOption(this.id, this.label);

  bool get isMascot => id == kMascotAvatarId;
  String? get url => isMascot
      ? null
      : 'https://api.dicebear.com/9.x/thumbs/png?seed=$id&radius=50';
  String? get asset => isMascot ? null : 'assets/avatars/$id.png';

  static const mascot = AvatarOption(kMascotAvatarId, 'Mes initiales');
}

const String kMascotAvatarId = '__mascotte__';

const List<AvatarOption> kAvatarOptions = [
  AvatarOption.mascot,
  AvatarOption('calmlotus', 'Bisou orange'),
  AvatarOption('softbreeze', 'Clin d’œil crème'),
  AvatarOption('gentlesun', 'Sourire bleu'),
  AvatarOption('peacedove', 'Sourire turquoise'),
  AvatarOption('warmharbor', 'Rire aux yeux fermés'),
  AvatarOption('quietsky', 'Yeux en cœur'),
  AvatarOption('kindfern', 'Visage paisible'),
  AvatarOption('mellowbloom', 'Bisou aux yeux plissés'),
];

AvatarOption? avatarOptionFromPfp(String? pfp) {
  if (isMascotAvatar(pfp)) return AvatarOption.mascot;
  return kAvatarOptions.where((option) => option.url == pfp).firstOrNull;
}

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

String avatarIdFromPfp(String? pfp) =>
    avatarOptionFromPfp(pfp)?.id ?? '__custom__';
