import 'package:material_ui/material_ui.dart';
import 'package:zenify/zenify.dart';
import '../controllers/mutation_controller.dart';
import '../models/models.dart';

/// Demonstrates ZenMutation features:
/// - Creating, updating, and deleting data
/// - Optimistic updates
/// - Mutation lifecycle callbacks (onMutate, onSuccess, onError, onSettled)
/// - Query invalidation after mutations
/// - Loading and error states
class MutationPage extends ZenView<MutationController> {
  const MutationPage({super.key});

  @override
  Widget build(BuildContext context, MutationController controller) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildInfoCard(controller),
        const SizedBox(height: 16),
        _buildCurrentPostSection(controller),
        const SizedBox(height: 16),
        _buildCreatePostSection(controller),
        const SizedBox(height: 16),
        _buildUpdatePostSection(controller),
        const SizedBox(height: 16),
        _buildDeletePostSection(controller),
        const SizedBox(height: 16),
        _buildLikePostSection(controller),
        const SizedBox(height: 16),
        _buildMutationStatusSection(controller),
      ],
    );
  }

  Widget _buildInfoCard(MutationController controller) {
    return Builder(builder: (context) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Card(
        color: isDark
            ? Colors.green.shade900.withValues(alpha: 0.3)
            : Colors.green.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.edit,
                      color: isDark ? Colors.greenAccent : Colors.green),
                  const SizedBox(width: 8),
                  const Text(
                    'ZenMutation Basics',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'This tab demonstrates mutation operations:\n'
                '• Create, Update, Delete operations\n'
                '• Optimistic updates for better UX\n'
                '• Lifecycle callbacks (onMutate, onSuccess, onError)\n'
                '• Automatic query invalidation\n'
                '• Loading and error state management',
                style: TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildCurrentPostSection(MutationController controller) {
    return ZenUpdater<MutationController>(
      builder: (context, controller) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Current Post',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                // Post Stepper / Browser
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios, size: 14),
                        tooltip: 'Previous Post',
                        visualDensity: VisualDensity.compact,
                        onPressed: controller.previousPost,
                      ),
                      ZenObserver(() => Text(
                            'Post #${controller.currentPostId.value}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          )),
                      IconButton(
                        icon: const Icon(Icons.arrow_forward_ios, size: 14),
                        tooltip: 'Next Post',
                        visualDensity: VisualDensity.compact,
                        onPressed: controller.nextPost,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ZenQueryBuilder<Post>(
              key: ValueKey(controller.currentPostQuery.queryKey),
              query: controller.currentPostQuery,
              builder: (context, post) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(child: Text('${post.id}')),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    post.title,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Post #${post.id} • ${post.createdAt.toString().split('.').first}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(post.content),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(Icons.favorite,
                                size: 20, color: Colors.red),
                            const SizedBox(width: 4),
                            Text('${post.likes} likes'),
                            const Spacer(),
                            // Direct inline Like action
                            ZenObserver(() => TextButton.icon(
                                  icon: const Icon(Icons.thumb_up_alt_outlined,
                                      size: 16),
                                  label: const Text('Like'),
                                  onPressed:
                                      controller.likeMutation.isLoading.value
                                          ? null
                                          : controller.likePost,
                                )),
                            // Direct inline Delete action
                            ZenObserver(() => TextButton.icon(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16, color: Colors.red),
                                  label: const Text('Delete',
                                      style: TextStyle(color: Colors.red)),
                                  onPressed:
                                      controller.deleteMutation.isLoading.value
                                          ? null
                                          : controller.deletePost,
                                )),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
              loading: () => const Card(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCreatePostSection(MutationController controller) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Create New Post',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller.titleController,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller.contentController,
              decoration: const InputDecoration(
                labelText: 'Content',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            ZenObserver(() {
              return ElevatedButton.icon(
                onPressed: controller.createMutation.isLoading.value
                    ? null
                    : controller.createPost,
                icon: controller.createMutation.isLoading.value
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                label: Text(
                  controller.createMutation.isLoading.value
                      ? 'Creating...'
                      : 'Create Post',
                ),
              );
            }),
            ZenObserver(() {
              if (controller.createMutation.isError) {
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Error: ${controller.createMutation.error.value}',
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                );
              }
              if (controller.createMutation.isSuccess) {
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '✓ Post created successfully!',
                    style:
                        TextStyle(color: Colors.green.shade700, fontSize: 12),
                  ),
                );
              }
              return const SizedBox.shrink();
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdatePostSection(MutationController controller) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Update Current Post',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Updates use optimistic UI - changes appear instantly!',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller.updateTitleController,
              decoration: const InputDecoration(
                labelText: 'New Title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            ZenObserver(() {
              return ElevatedButton.icon(
                onPressed: controller.updateMutation.isLoading.value
                    ? null
                    : controller.updatePost,
                icon: controller.updateMutation.isLoading.value
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.edit),
                label: Text(
                  controller.updateMutation.isLoading.value
                      ? 'Updating...'
                      : 'Update Post (Optimistic)',
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildDeletePostSection(MutationController controller) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Delete Post',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Deleting invalidates queries and loads the next post',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            ZenObserver(() {
              return ElevatedButton.icon(
                onPressed: controller.deleteMutation.isLoading.value
                    ? null
                    : controller.deletePost,
                icon: controller.deleteMutation.isLoading.value
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete),
                label: Text(
                  controller.deleteMutation.isLoading.value
                      ? 'Deleting...'
                      : 'Delete Post',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildLikePostSection(MutationController controller) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Like Post',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Likes update optimistically with rollback on error',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            ZenObserver(() {
              return ElevatedButton.icon(
                onPressed: controller.likeMutation.isLoading.value
                    ? null
                    : controller.likePost,
                icon: controller.likeMutation.isLoading.value
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.favorite),
                label: Text(
                  controller.likeMutation.isLoading.value
                      ? 'Liking...'
                      : 'Like Post ❤️',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.pink,
                  foregroundColor: Colors.white,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildMutationStatusSection(MutationController controller) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ZenObserver(() {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mutation Status',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Divider(),
              _buildMutationStatus(
                'Create',
                controller.createMutation.status.value,
                controller.createMutation.isLoading.value,
              ),
              _buildMutationStatus(
                'Update',
                controller.updateMutation.status.value,
                controller.updateMutation.isLoading.value,
              ),
              _buildMutationStatus(
                'Delete',
                controller.deleteMutation.status.value,
                controller.deleteMutation.isLoading.value,
              ),
              _buildMutationStatus(
                'Like',
                controller.likeMutation.status.value,
                controller.likeMutation.isLoading.value,
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildMutationStatus(
      String name, ZenMutationStatus status, bool isLoading) {
    Color statusColor;
    switch (status) {
      case ZenMutationStatus.loading:
        statusColor = Colors.blue;
        break;
      case ZenMutationStatus.success:
        statusColor = Colors.green;
        break;
      case ZenMutationStatus.error:
        statusColor = Colors.red;
        break;
      default:
        statusColor = Colors.grey;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('$name Mutation', style: const TextStyle(fontSize: 14)),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                status.toString().split('.').last,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
