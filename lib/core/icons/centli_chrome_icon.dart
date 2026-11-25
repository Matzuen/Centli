import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 重设计稿里的界面图标（导航 / 顶栏 / 快捷入口）。
///
/// 分类与账户图标仍走 [CentliIconChip] + `assets/icons/{food,money,…}`，这里不动。
enum CentliChromeIconData {
  home('home'),
  stats('stats'),
  wallet('wallet'),
  me('me'),
  plus('plus'),
  search('search'),
  scan('scan'),
  inbox('inbox'),
  bell('bell'),
  lock('lock'),
  book('book'),
  grid('grid'),
  pie('pie'),
  repeat('repeat'),
  spark('spark'),
  widget('widget'),
  fx('fx'),
  export('export'),
  import('import'),
  trash('trash'),
  history('history'),
  info('info'),
  eye('eye'),
  eyeOff('eyeoff'),
  cal('cal'),
  chevRight('chev-r'),
  chevLeft('chev-l'),
  chevDown('chev-d'),
  close('close'),
  check('check'),
  swap('swap'),
  edit('edit'),
  receipt('receipt'),
  palette('palette'),
  shield('shield'),
  arrOut('arr-out'),
  arrIn('arr-in'),
  filter('filter'),
  tag('tag'),
  camera('camera'),
  clip('clip'),
  undo('undo'),
  moon('moon'),
  sun('sun'),
  cloud('cloud'),
  bolt('bolt'),
  bksp('bksp'),
  split('split');

  const CentliChromeIconData(this.assetName);
  final String assetName;

  String get assetPath => 'assets/icons/chrome/$assetName.svg';
}

class CentliChromeIcon extends StatelessWidget {
  const CentliChromeIcon(
    this.icon, {
    super.key,
    this.size = 22,
    this.color,
  });

  final CentliChromeIconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).iconTheme.color;
    return SvgPicture.asset(
      icon.assetPath,
      width: size,
      height: size,
      colorFilter: resolved == null
          ? null
          : ColorFilter.mode(resolved, BlendMode.srcIn),
      fit: BoxFit.contain,
    );
  }
}
