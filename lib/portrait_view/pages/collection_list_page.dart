part of "../../base/widgets/collection_list.dart";

extension _CollectionListPage on CollectionListState {
  Widget pageView(BuildContext context) {
    return myScaffold(
      context: context,
      body: ListenableBuilder(
        listenable: Listenable.merge([isListViewNotifier, changeNotifier]),
        builder: (context, child) {
          if (preparing) {
            return CollectionSkeleton(
              grid: !(isListViewNotifier?.value ?? false),
            );
          }
          return (isListViewNotifier?.value ?? false)
              ? listView()
              : pageGridView();
        },
      ),
      title: title,
      actions: [searchField(searchHint), moreButton(context)],
    );
  }

  Widget searchField(String hintText) {
    return MySearchField(
      hintText: hintText,
      textController: textController,
      onSearchTextChanged: updateCurrentList,
    );
  }

  Widget moreButton(BuildContext context) {
    return IconButton(
      icon: Icon(Icons.more_vert),
      onPressed: () {
        tryVibrate();

        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          useRootNavigator: true,
          builder: (context) {
            return moreSheet(context);
          },
        );
      },
    );
  }

  Widget moreSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return MySheet(
      height: 300,
      Column(
        children: [
          ListTile(title: Text(l10n.settings)),
          MyDivider(thickness: 0.5, height: 1, color: dividerColor),

          Expanded(
            child: ListView(
              children: [
                if (isListViewNotifier != null)
                  ListTile(
                    leading: ValueListenableBuilder(
                      valueListenable: isListViewNotifier!,
                      builder: (context, value, child) {
                        return ImageIcon(value ? listImage : gridImage);
                      },
                    ),
                    title: Text(
                      l10n.view,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    visualDensity: const VisualDensity(
                      horizontal: 0,
                      vertical: -4,
                    ),
                    trailing: MySwitch(
                      trueText: l10n.list,
                      falseText: l10n.grid,
                      valueNotifier: isListViewNotifier!,
                      onToggleCallBack: () {
                        setting.save();
                      },
                    ),
                  ),

                ListenableBuilder(
                  listenable: Listenable.merge([isListViewNotifier]),
                  builder: (context, child) {
                    if (isListViewNotifier?.value ?? false) {
                      return SizedBox.shrink();
                    }
                    return ListTile(
                      leading: ImageIcon(pictureImage),
                      title: Text(
                        l10n.pictureSize,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      trailing: MySwitch(
                        trueText: l10n.large,
                        falseText: l10n.small,
                        valueNotifier: useLargePictureNotifier,
                        onToggleCallBack: () {
                          setting.save();
                        },
                      ),
                    );
                  },
                ),

                if (randomizeNotifier != null && sortKeyOptions == null)
                  ListTile(
                    leading: ImageIcon(sequenceImage),
                    title: Text(
                      l10n.order,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    visualDensity: const VisualDensity(
                      horizontal: 0,
                      vertical: -4,
                    ),
                    trailing: MySwitch(
                      trueText: l10n.randomize,
                      falseText: l10n.normal,
                      valueNotifier: randomizeNotifier!,
                      onToggleCallBack: () {
                        setting.save();
                        updateCurrentList();
                      },
                    ),
                  ),

                ListenableBuilder(
                  listenable: Listenable.merge([
                    isAscendingNotifier,
                    randomizeNotifier,
                  ]),
                  builder: (_, _) {
                    if (isAscendingNotifier == null) {
                      return SizedBox();
                    }
                    // Albums and artists fold this into their sort dialog.
                    if (sortKeyOptions != null) {
                      return SizedBox();
                    }
                    if (randomizeNotifier?.value ?? false) {
                      return SizedBox();
                    }
                    return ListTile(
                      visualDensity: const VisualDensity(
                        horizontal: 0,
                        vertical: -4,
                      ),
                      trailing: MySwitch(
                        trueText: l10n.ascending,
                        falseText: l10n.descending,
                        valueNotifier: isAscendingNotifier!,
                        onToggleCallBack: () {
                          setting.save();
                        },
                      ),
                    );
                  },
                ),
                if (sortKeyNotifier != null && sortKeyOptions != null)
                  sortKeyTile(context),
                ...sheetExtras(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget listView() {
    final list = ListView.builder(
      controller: scrollController,
      // No itemExtent: a row grows with the text scale, and the albums and
      // artists rows carry a third line the other layers do not.
      itemCount: currentPictureList.length + 1,
      itemBuilder: (context, index) {
        if (index >= currentPictureList.length) {
          // The last row must clear the floating play bar while a song is
          // loaded, and stay tight against the list's own padding otherwise.
          return SizedBox(height: contentBottomInset(context, base: 16));
        }
        final info = currentRowInfoList == null
            ? null
            : currentRowInfoList![index];
        return _CollectionListRow(
          heroTag: heroTagAt(index),
          picture: currentPictureList[index],
          fallbackPicture: fallbackPictureAt(index),
          title: currentTextList[index],
          subtitle: info != null
              ? info.subtitle
              : currentSubtitleList != null
              ? currentSubtitleList![index]
              : currentSubCountList == null
              ? null
              : AppLocalizations.of(
                  context,
                ).songCount(currentSubCountList![index]),
          cells: info?.cells ?? const [],
          starredNotifier: info?.starredNotifier,
          onStarTap: info?.onStarTap,
          onTap: () {
            currentOnTapList[index].call();
          },
          onLongPress: currentOnLongPressList == null
              ? null
              : () => currentOnLongPressList![index].call(),
        );
      },
    );
    if (!autoRevealScrollbar) {
      return list;
    }
    return AutoRevealScrollbar(controller: scrollController, child: list);
  }

  Widget pageGridView() {
    return ValueListenableBuilder(
      valueListenable: useLargePictureNotifier,
      builder: (context, useLargePicture, child) {
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            contentBottomInset(context, base: 16),
          ),
          gridDelegate: MyGirdDelegate(
            maxCrossAxisExtent: useLargePicture ? 240 : 120,
            crossAxisSpacing: 10,
            mainAxisSpacing: 5,
            textExtent: 25,
          ),
          itemCount: currentPictureList.length + (useLargePicture ? 2 : 3),
          itemBuilder: (context, index) {
            if (index >= currentPictureList.length) {
              return SizedBox();
            }
            final picture = currentPictureList[index];
            final text = currentTextList[index];

            return LayoutBuilder(
              builder: (context, constraints) {
                return Column(
                  children: [
                    GestureDetector(
                      child: Hero(
                        tag: heroTagAt(index),
                        transitionOnUserGestures: true,
                        child: CoverArtWidget(
                          size: constraints.maxWidth,
                          borderRadius: constraints.maxWidth / 10,
                          picture: picture,
                          fallbackPicture: fallbackPictureAt(index),
                        ),
                      ),
                      onTap: () {
                        currentOnTapList[index].call();
                      },
                      onLongPress: currentOnLongPressList == null
                          ? null
                          : () => currentOnLongPressList![index].call(),
                    ),
                    SizedBox(
                      width: constraints.maxWidth - 10,
                      child: Text(
                        text,
                        style: TextStyle(overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

/// One row of the list view: the cover on the left, then a title, an optional
/// subtitle and an optional information line, and the favourite mark at the
/// right edge. The row sizes itself, so a large text scale only makes it taller
/// instead of clipping a line.
class _CollectionListRow extends StatelessWidget {
  const _CollectionListRow({
    required this.heroTag,
    required this.picture,
    required this.fallbackPicture,
    required this.title,
    required this.subtitle,
    required this.cells,
    required this.starredNotifier,
    required this.onStarTap,
    required this.onTap,
    required this.onLongPress,
  });

  final String heroTag;
  final MyPicture? picture;
  final MyPicture? fallbackPicture;
  final String title;
  final String? subtitle;
  final List<CollectionInfoCell> cells;
  final ValueListenable<bool>? starredNotifier;
  final VoidCallback? onStarTap;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final secondaryColor = colorManager.getSpecificTextColor().withAlpha(150);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Hero(
              tag: heroTag,
              transitionOnUserGestures: true,
              child: CoverArtWidget(
                size: 56,
                borderRadius: 6,
                picture: picture,
                fallbackPicture: fallbackPicture,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      height: 1.3,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: secondaryColor,
                      ),
                    ),
                  ],
                  if (cells.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    // A Wrap rather than a Row: at a large text scale the
                    // figures move to a second line instead of overflowing.
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final cell in cells)
                          _infoCell(cell, secondaryColor),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (starredNotifier != null) ...[
              const SizedBox(width: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onStarTap == null
                    ? null
                    : () {
                        tryVibrateLight();
                        onStarTap!();
                      },
                child: Padding(
                  // The icon is 20px; the padding gives the heart a finger
                  // sized target without making the row any taller than the
                  // 56px cover already does.
                  padding: const EdgeInsets.all(6),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: starredNotifier!,
                    builder: (context, starred, child) {
                      return MorphFavoriteIcon(
                        active: starred,
                        size: 20,
                        inactiveColor: secondaryColor,
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _infoCell(CollectionInfoCell cell, Color color) {
    final text = Text(
      cell.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, height: 1.2, color: color),
    );
    if (cell.icon == null) {
      return text;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ImageIcon(cell.icon, size: 13, color: color),
        const SizedBox(width: 3),
        text,
      ],
    );
  }
}
