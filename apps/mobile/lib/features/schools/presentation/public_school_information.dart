import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/edu_theme.dart';
import '../data/public_school_homepage.dart';
import '../domain/school_brand.dart';

/// Optional public information; never read until the exact branded profile is
/// already shown and the viewer deliberately opens this section.
class PublicSchoolInformation extends ConsumerStatefulWidget {
  const PublicSchoolInformation({required this.slug, super.key});
  final SchoolSlug slug;

  @override
  ConsumerState<PublicSchoolInformation> createState() =>
      _PublicSchoolInformationState();
}

class _PublicSchoolInformationState
    extends ConsumerState<PublicSchoolInformation> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final source = publishedSchoolHomepageProvider(widget.slug);
    if (!_opened) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () {
            ref.invalidate(source);
            setState(() => _opened = true);
          },
          child: const Text('Read published school information'),
        ),
      );
    }
    final result = ref.watch(source);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: EduSpace.m,
      children: [
        Wrap(
          spacing: EduSpace.s,
          runSpacing: EduSpace.xs,
          children: [
            OutlinedButton(
              onPressed: () => setState(() => _opened = false),
              child: const Text('Hide published school information'),
            ),
            if (!result.isLoading)
              TextButton(
                onPressed: () => ref.invalidate(source),
                child: const Text('Refresh school information'),
              ),
          ],
        ),
        result.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const Align(
            alignment: AlignmentDirectional.centerStart,
            child: CircularProgressIndicator(
              semanticsLabel: 'Loading published school information',
            ),
          ),
          error: (_, _) => Semantics(
            liveRegion: true,
            child: const Text('Published school information is unavailable.'),
          ),
          data: (blocks) => blocks.isEmpty
              ? Semantics(
                  liveRegion: true,
                  child: const Text(
                    'No school information is currently published here.',
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: EduSpace.s,
                  children: [
                    for (final block in blocks)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(EduSpace.m),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: EduSpace.s,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  block.heading,
                                  style: theme.textTheme.titleLarge,
                                ),
                              ),
                              if (block.body case final paragraph?)
                                Text(paragraph),
                              for (final entry in block.entries) ...[
                                Text(
                                  entry.question,
                                  style: theme.textTheme.titleSmall,
                                ),
                                Text(entry.answer),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
