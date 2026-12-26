import 'package:flutter/widgets.dart';

import 'page_shape.dart';
import 'theme.dart';

/// The name, what is going on, and the buttons for the whole page.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.shape, required this.news, required this.buttons});

  final PageShape shape;
  final String news;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final size = shape.isLow ? 24.0 : (shape.isSmall ? 27.0 : 30.0);
    final name = Text('Mergeboard', style: Letters.title.copyWith(fontSize: size));
    final news = Semantics(
      liveRegion: true,
      child: Text(
        this.news,
        style: Letters.body.copyWith(fontSize: shape.isSmall || shape.isLow ? 15.5 : 17, height: 1.2),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final buttons = Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: this.buttons);
    if (shape.hasTallHeader) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              // The smallest phones have no room for big letters.
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: name),
              ),
              buttons,
            ],
          ),
          SizedBox(
            height: 41,
            child: Align(alignment: Alignment.centerLeft, child: news),
          ),
        ],
      );
    }
    return Row(
      children: [
        name,
        SizedBox(width: shape.isLow ? 18 : 26),
        Expanded(child: news),
        const SizedBox(width: 20),
        buttons,
      ],
    );
  }
}
