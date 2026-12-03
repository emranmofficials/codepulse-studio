import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/github_service.dart';

class GitHubScreen extends ConsumerStatefulWidget {
  const GitHubScreen({super.key});

  @override
  ConsumerState<GitHubScreen> createState() => _GitHubScreenState();
}

class _GitHubScreenState extends ConsumerState<GitHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  final _quickCloneCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _quickCloneCtrl.dispose();
    super.dispose();
  }

  Future<void> _showTokenDialog() async {
    final patCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect GitHub Account'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste a GitHub Personal Access Token (PAT) with repo scope. Stored locally inside Android Keystore.',
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(
                  const ClipboardData(text: GitHubService.tokenCreationUrl),
                );
                context.push(
                  AppRoutes.browser,
                  extra: GitHubService.tokenCreationUrl,
                );
              },
              icon: const Icon(Icons.open_in_browser_rounded, size: 18),
              label: const Text('Create Token in Browser'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: patCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'GitHub Token (ghp_...)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await ref
                  .read(githubProvider.notifier)
                  .saveTokenAndConnect(patCtrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    patCtrl.dispose();
  }

  Future<void> _cloneFromInput(String repoInput, {String branch = ''}) async {
    try {
      final cloned = await ref
          .read(githubProvider.notifier)
          .cloneRepository(repoInput: repoInput, branch: branch);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cloned $cloned into active workspace!')),
      );
      context.go(AppRoutes.files);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Clone failed: $e')));
    }
  }

  Future<void> _showCreateRepoDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var isPrivate = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Create GitHub Repository'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Repository Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Description (Optional)',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Private Repository'),
                value: isPrivate,
                onChanged: (v) => setDialogState(() => isPrivate = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                try {
                  final created = await ref
                      .read(githubProvider.notifier)
                      .createRepo(
                        name: nameCtrl.text,
                        description: descCtrl.text,
                        isPrivate: isPrivate,
                      );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Created ${created.fullName}')),
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('Create failed: $e')),
                    );
                  }
                }
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _showPushDialog(List<GitHubRepo> repos) async {
    final repoCtrl = TextEditingController(
      text: repos.isNotEmpty ? repos.first.fullName : '',
    );
    final branchCtrl = TextEditingController(
      text: repos.isNotEmpty ? repos.first.defaultBranch : 'main',
    );
    final msgCtrl = TextEditingController(
      text: 'Update workspace from CodePulse Studio',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Push Workspace to GitHub'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: repoCtrl,
                decoration: const InputDecoration(
                  labelText: 'Target Repo (owner/repo)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: branchCtrl,
                decoration: const InputDecoration(labelText: 'Branch'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: msgCtrl,
                decoration: const InputDecoration(labelText: 'Commit Message'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final target = GitHubService.parseOwnerRepo(repoCtrl.text);
              if (target == null) return;
              Navigator.of(ctx).pop();
              try {
                final res = await ref
                    .read(githubProvider.notifier)
                    .pushActiveWorkspace(
                      fullName: target,
                      branch: branchCtrl.text.trim().isEmpty
                          ? 'main'
                          : branchCtrl.text.trim(),
                      commitMessage: msgCtrl.text.trim().isEmpty
                          ? 'Update from CodePulse Studio'
                          : msgCtrl.text.trim(),
                    );
                if (!mounted) return;
                final errNote = res.errors.isEmpty
                    ? ''
                    : ' (${res.errors.length} failed)';
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Pushed ${res.pushed} file(s) to $target$errNote',
                    ),
                  ),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('Push failed: $e')));
              }
            },
            child: const Text('Commit & Push'),
          ),
        ],
      ),
    );

    repoCtrl.dispose();
    branchCtrl.dispose();
    msgCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gh = ref.watch(githubProvider);
    final activeProj = ref.watch(
      workspaceProvider.select((w) => w.activeProject),
    );
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('GitHub & Source Control'),
        actions: [
          if (gh.loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              tooltip: 'Refresh',
              onPressed: () async {
                await ref.read(githubProvider.notifier).refreshLocalChanges();
                if (gh.hasToken) {
                  await ref
                      .read(githubProvider.notifier)
                      .refreshAccountAndRepos();
                }
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: 'Changes (${gh.localChanges.length})'),
            Tab(text: 'Repos (${gh.repos.length})'),
            const Tab(text: 'Clone / Search'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Tab 1: Offline Diff Changes, Commit Checkpoint & Push to GitHub
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeProj?.name ?? 'No Active Project',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Comparing workspace against: ${gh.baselineLabel ?? 'Initial Empty Baseline'}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: activeProj == null
                                ? null
                                : () async {
                                    await ref
                                        .read(checkpointsProvider.notifier)
                                        .createCheckpoint(
                                          label:
                                              'Commit (${gh.localChanges.length} changes)',
                                        );
                                    await ref
                                        .read(githubProvider.notifier)
                                        .refreshLocalChanges();
                                  },
                            icon: const Icon(Icons.commit_rounded, size: 18),
                            label: const Text('Commit Checkpoint'),
                          ),
                          FilledButton.icon(
                            onPressed: activeProj == null || !gh.hasToken
                                ? null
                                : () => _showPushDialog(gh.repos),
                            icon: const Icon(
                              Icons.cloud_upload_outlined,
                              size: 18,
                            ),
                            label: const Text('Push to GitHub'),
                          ),
                          if (!gh.hasToken)
                            TextButton.icon(
                              onPressed: _showTokenDialog,
                              icon: const Icon(Icons.key_rounded, size: 18),
                              label: const Text('Sign in with PAT'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (gh.localChanges.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Working tree clean against latest checkpoint.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (final change in gh.localChanges)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: switch (change.kind) {
                          FileChangeKind.added =>
                            pulse.emeraldSuccess.withValues(alpha: 0.16),
                          FileChangeKind.deleted => scheme.error.withValues(
                            alpha: 0.16,
                          ),
                          FileChangeKind.modified =>
                            pulse.amberWarning.withValues(alpha: 0.16),
                        },
                        child: Text(
                          switch (change.kind) {
                            FileChangeKind.added => 'A',
                            FileChangeKind.deleted => 'D',
                            FileChangeKind.modified => 'M',
                          },
                          style: textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: switch (change.kind) {
                              FileChangeKind.added => pulse.emeraldSuccess,
                              FileChangeKind.deleted => scheme.error,
                              FileChangeKind.modified => pulse.amberWarning,
                            },
                          ),
                        ),
                      ),
                      title: Text(
                        change.relativePath,
                        style: pulse.monoStyle(context),
                      ),
                      trailing: const Icon(
                        Icons.compare_arrows_rounded,
                        size: 18,
                      ),
                      onTap: () => context.push(
                        AppRoutes.diff,
                        extra: DiffViewerArgs(
                          relativePath: change.relativePath,
                          unifiedDiff: change.unifiedDiff,
                        ),
                      ),
                    ),
                  ),
            ],
          ),

          // Tab 2: GitHub Account & My Repositories
          !gh.hasToken
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.hub_outlined,
                          size: 48,
                          color: scheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Connect Your GitHub Account',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'List private/public repositories, 1-tap clone into workspaces, create new repos, and commit/push code cleanly over HTTPS.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _showTokenDialog,
                          icon: const Icon(Icons.key_rounded),
                          label: const Text('Sign In with GitHub Token'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: gh.repos.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              CircleAvatar(
                                child: Text(
                                  (gh.account?.login ?? 'G')
                                      .substring(0, 1)
                                      .toUpperCase(),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      gh.account?.name ??
                                          gh.account?.login ??
                                          'GitHub User',
                                      style: textTheme.titleSmall,
                                    ),
                                    Text(
                                      '@${gh.account?.login ?? ''}',
                                      style: pulse.monoStyle(
                                        context,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Create Repo',
                                onPressed: _showCreateRepoDialog,
                                icon: const Icon(Icons.add_box_outlined),
                              ),
                              IconButton(
                                tooltip: 'Sign Out',
                                onPressed: () =>
                                    ref.read(githubProvider.notifier).signOut(),
                                icon: Icon(
                                  Icons.logout_rounded,
                                  color: scheme.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final repo = gh.repos[index - 1];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                repo.fullName,
                                style: textTheme.titleSmall,
                              ),
                            ),
                            if (repo.isPrivate)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  'Private',
                                  style: textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          repo.description.isEmpty
                              ? '${repo.language.isEmpty ? 'Code' : repo.language} · ★ ${repo.stars}'
                              : repo.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: gh.loading
                              ? null
                              : () => _cloneFromInput(
                                  repo.fullName,
                                  branch: repo.defaultBranch,
                                ),
                          child: const Text('Clone'),
                        ),
                      ),
                    );
                  },
                ),

          // Tab 3: Direct Clone by URL & Search Public GitHub Repos
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _quickCloneCtrl,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'owner/repo or https://github.com/…',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: gh.loading
                          ? null
                          : () => _cloneFromInput(_quickCloneCtrl.text),
                      child: const Text('Clone'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'Search GitHub repositories…',
                        ),
                        onSubmitted: (q) =>
                            ref.read(githubProvider.notifier).searchPublic(q),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: gh.loading
                          ? null
                          : () => ref
                                .read(githubProvider.notifier)
                                .searchPublic(_searchCtrl.text),
                      child: const Text('Search'),
                    ),
                  ],
                ),
                if (gh.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    gh.error!,
                    style: textTheme.labelSmall?.copyWith(color: scheme.error),
                  ),
                ],
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    itemCount: gh.searchResults.length,
                    itemBuilder: (context, index) {
                      final r = gh.searchResults[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(r.fullName, style: textTheme.titleSmall),
                          subtitle: Text(
                            r.description.isEmpty
                                ? '${r.language} · ★ ${r.stars}'
                                : '${r.description} · ★ ${r.stars}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: gh.loading
                                ? null
                                : () => _cloneFromInput(
                                    r.fullName,
                                    branch: r.defaultBranch,
                                  ),
                            child: const Text('Clone'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
