import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/edu_theme.dart';
import '../data/public_academic_programs.dart';
import '../domain/school_brand.dart';

/// Optional public information; never read until the exact branded profile is
/// already shown and the viewer deliberately opens this section.
class PublicAcademicPrograms extends ConsumerStatefulWidget {
  const PublicAcademicPrograms({required this.slug, super.key});
  final SchoolSlug slug;

  @override
  ConsumerState<PublicAcademicPrograms> createState() =>
      _PublicAcademicProgramsState();
}

class _PublicAcademicProgramsState
    extends ConsumerState<PublicAcademicPrograms> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final source = publishedAcademicProgramsProvider(widget.slug);
    if (!_opened) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () {
            ref.invalidate(source);
            setState(() => _opened = true);
          },
          child: const Text('Read published academic programs'),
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
              child: const Text('Hide published academic programs'),
            ),
            if (!result.isLoading)
              TextButton(
                onPressed: () => ref.invalidate(source),
                child: const Text('Refresh academic programs'),
              ),
          ],
        ),
        result.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const Align(
            alignment: AlignmentDirectional.centerStart,
            child: CircularProgressIndicator(
              semanticsLabel: 'Loading published academic programs',
            ),
          ),
          error: (_, _) => Semantics(
            liveRegion: true,
            child: const Text('Published academic programs are unavailable.'),
          ),
          data: (page) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: EduSpace.s,
            children: [
              Semantics(
                header: true,
                child: Text(
                  page.title,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              for (final block in page.blocks)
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
                        for (final entry in block.items) ...[
                          Text(
                            entry.title,
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(entry.summary),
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
