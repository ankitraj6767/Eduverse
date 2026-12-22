import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/edu_theme.dart';
import '../data/school_providers.dart';
import '../domain/school_brand.dart';
import 'public_school_information.dart';
import 'public_academic_programs.dart';

class FindSchoolScreen extends StatefulWidget {
  const FindSchoolScreen({super.key});

  @override
  State<FindSchoolScreen> createState() => _FindSchoolScreenState();
}

class _FindSchoolScreenState extends State<FindSchoolScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _open() {
    if (!_form.currentState!.validate()) return;
    final slug = SchoolSlug.tryParse(_code.text)!;
    FocusScope.of(context).unfocus();
    context.push('/schools/${slug.value}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = Container(
      padding: const EdgeInsets.all(EduSpace.l),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(EduSpace.radius),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Eyebrow('SCHOOL ACCESS'),
            const SizedBox(height: EduSpace.s),
            Text('Find your school', style: theme.textTheme.headlineMedium),
            const SizedBox(height: EduSpace.xs),
            Text(
              'Use the school code provided by your school office.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: EduSpace.l),
            TextFormField(
              controller: _code,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.go,
              decoration: const InputDecoration(
                labelText: 'School code',
                hintText: 'e.g. oak-grove',
                prefixIcon: Icon(Icons.apartment_outlined),
              ),
              onFieldSubmitted: (_) => _open(),
              validator: (raw) => SchoolSlug.tryParse(raw ?? '') == null
                  ? 'Enter a valid school code, such as oak-grove.'
                  : null,
            ),
            const SizedBox(height: EduSpace.m),
            FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Open school'),
            ),
            TextButton.icon(
              onPressed: () => context.push('/workspace'),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Private school workspace'),
            ),
          ],
        ),
      ),
    );
    const hero = _SchoolHero();
    return _SchoolFrame(
      child: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth >= EduSpace.breakpoint
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(child: hero),
                  const SizedBox(width: EduSpace.l),
                  Expanded(child: form),
                ],
              )
            : Column(
                children: [
                  hero,
                  const SizedBox(height: EduSpace.l),
                  form,
                ],
              ),
      ),
    );
  }
}

class SchoolScreen extends ConsumerStatefulWidget {
  const SchoolScreen({required this.rawSlug, super.key});

  final String rawSlug;

  @override
  ConsumerState<SchoolScreen> createState() => _SchoolScreenState();
}

class _SchoolScreenState extends ConsumerState<SchoolScreen> {
  late final AppLifecycleListener _lifecycle;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _reloadPublicProfile);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  void _reloadPublicProfile() {
    // Covered public profiles should not fetch or reset the active route.
    if (!mounted || _route?.isCurrent != true) return;
    final slug = SchoolSlug.tryParse(widget.rawSlug);
    if (slug != null) ref.invalidate(schoolBrandProvider(slug));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slug = SchoolSlug.tryParse(widget.rawSlug);
    if (slug == null) {
      return const SchoolStatusScreen(
        title: 'Invalid school code',
        message: 'Return to school search and enter a code from your school.',
      );
    }
    final school = ref.watch(schoolBrandProvider(slug));
    return school.when(
      skipLoadingOnRefresh: false,
      data: (brand) => _BrandedSchool(brand: brand),
      loading: () => const _SchoolFrame(
        back: true,
        child: _StatusCard(
          icon: Icons.hourglass_top_rounded,
          title: 'Finding your school',
          message: 'Checking the school directory.',
          loading: true,
        ),
      ),
      error: (error, _) {
        final kind = error is SchoolFailure
            ? error.kind
            : SchoolFailureKind.unavailable;
        final (title, message) = switch (kind) {
          SchoolFailureKind.notFound => (
            'School not found',
            'Check the code with your school. The school may not have enabled public access.',
          ),
          SchoolFailureKind.unavailable => (
            'Could not reach the directory',
            'Check your connection and try again.',
          ),
          SchoolFailureKind.invalidResponse => (
            'School details unavailable',
            'The directory returned incomplete details. Please try again later.',
          ),
          SchoolFailureKind.configuration => (
            'School directory is not configured',
            'Ask your Eduverse administrator to check the app’s API settings.',
          ),
        };
        return SchoolStatusScreen(
          title: title,
          message: message,
          retry: kind == SchoolFailureKind.unavailable
              ? () => ref.invalidate(schoolBrandProvider(slug))
              : null,
        );
      },
    );
  }
}

class SchoolStatusScreen extends StatelessWidget {
  const SchoolStatusScreen({
    required this.title,
    required this.message,
    this.retry,
    super.key,
  });

  final String title;
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => _SchoolFrame(
    back: true,
    child: _StatusCard(
      icon: Icons.search_off_rounded,
      title: title,
      message: message,
      retry: retry,
    ),
  );
}

class _BrandedSchool extends StatelessWidget {
  const _BrandedSchool({required this.brand});
  final SchoolBrand brand;

  @override
  Widget build(BuildContext context) {
    final theme = EduTheme.build(
      Theme.of(context).brightness,
      brand: Color(brand.brandColor),
    );
    return Theme(
      data: theme,
      child: _SchoolFrame(
        back: true,
        child: Builder(
          builder: (context) {
            final colors = Theme.of(context).colorScheme;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SchoolHero(brand: brand),
                const SizedBox(height: EduSpace.l),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(EduSpace.radius),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.badge_outlined),
                        title: const Text('School code'),
                        subtitle: Text(brand.slug.value),
                      ),
                      const Divider(
                        indent: 56,
                        endIndent: EduSpace.m,
                        height: 1,
                      ),
                      ListTile(
                        leading: const Icon(Icons.language_outlined),
                        title: const Text('School locale'),
                        subtitle: Text(brand.locale),
                      ),
                      const Divider(
                        indent: 56,
                        endIndent: EduSpace.m,
                        height: 1,
                      ),
                      ListTile(
                        leading: const Icon(Icons.schedule_outlined),
                        title: const Text('School time zone'),
                        subtitle: Text(brand.timezone),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: EduSpace.l),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    onPressed: () => context.push(
                      '/schools/${brand.slug.value}/admission-forms',
                    ),
                    icon: const Icon(Icons.description_outlined),
                    label: const Text('Browse admission forms'),
                  ),
                ),
                const SizedBox(height: EduSpace.s),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: () => context.go('/'),
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Find another school'),
                  ),
                ),
                const SizedBox(height: EduSpace.s),
                PublicSchoolInformation(
                  key: ValueKey(brand.slug),
                  slug: brand.slug,
                ),
                const SizedBox(height: EduSpace.s),
                PublicAcademicPrograms(
                  key: ValueKey(('programs', brand.slug)),
                  slug: brand.slug,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SchoolFrame extends StatelessWidget {
  const _SchoolFrame({required this.child, this.back = false});
  final bool back;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: const Text('Eduverse'),
      leading: back
          ? IconButton(
              tooltip: 'Back to school search',
              icon: const BackButtonIcon(),
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/'),
            )
          : const Icon(Icons.school_outlined),
    ),
    body: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          EduSpace.m,
          EduSpace.m,
          EduSpace.m,
          EduSpace.xxl,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: child,
          ),
        ),
      ),
    ),
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text, {this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.labelMedium?.copyWith(
      color: color ?? Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.5,
    ),
  );
}

class _SchoolHero extends StatelessWidget {
  const _SchoolHero({this.brand});
  final SchoolBrand? brand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(EduSpace.l),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(EduSpace.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(Icons.school_rounded, color: colors.onPrimary),
            ),
          ),
          const SizedBox(height: EduSpace.xl),
          _Eyebrow(
            brand == null ? 'EDUVERSE DIRECTORY' : 'PUBLIC SCHOOL PROFILE',
            color: colors.onPrimaryContainer,
          ),
          const SizedBox(height: EduSpace.s),
          Semantics(
            header: true,
            child: Text(
              brand?.displayName ?? 'Your school starts here.',
              style: theme.textTheme.displaySmall?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: EduSpace.m),
          Text(
            brand == null
                ? 'Enter your school code to open its official profile.'
                : 'School identity and settings published by this institution.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colors.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.title,
    required this.message,
    required this.icon,
    this.retry,
    this.loading = false,
  });
  final String title;
  final String message;
  final IconData icon;
  final bool loading;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(EduSpace.l),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(EduSpace.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (loading)
              const CircularProgressIndicator(
                semanticsLabel: 'Loading school directory',
              )
            else
              ExcludeSemantics(
                child: Icon(icon, color: theme.colorScheme.primary),
              ),
            const SizedBox(height: EduSpace.l),
            Text(title, style: theme.textTheme.headlineMedium),
            const SizedBox(height: EduSpace.xs),
            Text(message, style: theme.textTheme.bodyLarge),
            if (retry != null) ...[
              const SizedBox(height: EduSpace.m),
              FilledButton(onPressed: retry, child: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}
