// my_sticker_tile.dart — one My Stickers thumbnail, shared by
// the video editor's and the photo editor's Sticker panels
// (wave 39): the two panels are one family and show the SAME
// shelf (storage/my_stickers_store.dart), so the tile that
// stands for a shelf copy is one widget, not two copies of it.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

// The answer a My Stickers photo pick hands back: the picked
// photo's path and its display name (the shelf's stored copy
// keeps a sanitised form of the name). Both Sticker panels'
// "Add a sticker photo" goes through a seam returning this
// (see HomeScreen.stickerImagePicker), so a widget test can
// drive the shelf's add/choose/delete flow without the
// platform picker — the overlayPicker seam, mirrored. The
// typedef lives here, with the tile, because both panels
// share this file and neither should import the other.
typedef StickerImagePick = ({String path, String name});

// One shelf copy's thumbnail: the photo itself (a stand-in icon
// when its file cannot be read — a shelf entry whose copy has
// left the phone still shows, and can still be removed), the
// accent outline while it is the current sticker, and a small
// ✕ in its corner that removes the copy from the shelf. A tap
// chooses it as the sticker; a long-press removes it too —
// both doors to the delete, like the My Looks tiles.
class MyStickerTile extends StatelessWidget {
  // The stored copy's path (the shelf entry this tile stands
  // for, and its keys' suffix).
  final String path;

  // True when this photo is the sticker currently chosen.
  final bool selected;

  // The theme accent, used to mark the chosen tile.
  final Color accent;

  // A tap: choose this photo as the sticker.
  final VoidCallback onChoose;

  // The ✕ (or a long-press): remove this copy from the shelf.
  final VoidCallback onDelete;

  const MyStickerTile({
    super.key,
    required this.path,
    required this.selected,
    required this.accent,
    required this.onChoose,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // The photo, in a rounded square with the chosen
        // outline.
        InkWell(
          // A key so tests can address this tile directly.
          key: ValueKey<String>('my-sticker-$path'),
          onTap: onChoose,
          onLongPress: onDelete,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              border: Border.all(
                color: selected ? accent : Colors.white24,
                width: selected ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.file(
                File(path),
                fit: BoxFit.cover,
                // A copy that cannot decode shows a plain
                // stand-in, never an error box (the My logo
                // tile's habit).
                errorBuilder: (_, _, _) => const Center(
                  child: Icon(
                    Icons.image_not_supported_outlined,
                    size: 20,
                  ),
                ),
              ),
            ),
          ),
        ),
        // The delete ✕, in the tile's top-right corner: a small
        // dark disc with a white cross, big enough to tap.
        Positioned(
          top: 2,
          right: 2,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: InkWell(
              // A key so tests can address the delete directly.
              key: ValueKey<String>('my-sticker-delete-$path'),
              onTap: onDelete,
              customBorder: const CircleBorder(),
              child: const Padding(
                padding: EdgeInsets.all(3),
                child: Icon(Icons.close, size: 12, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
