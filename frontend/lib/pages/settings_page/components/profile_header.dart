import 'package:flutter/material.dart';
import 'package:tracko/models/user.dart';

/// Who is logged in. [user] is null while that is not known.
class ProfileHeader extends StatelessWidget {
  final User? user;

  const ProfileHeader({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detailStyle = TextStyle(
      color: theme.brightness == Brightness.dark
          ? Colors.grey[400]
          : Colors.grey[600],
      fontSize: 14,
    );
    final picture = user?.profilePic ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30.0,
            backgroundColor: theme.primaryColor.withOpacity(0.1),
            child: picture.isEmpty
                ? Image.asset("assets/images/user-avatar.png")
                : ClipOval(child: Image.network(picture)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user?.name ?? "Guest",
                  style: const TextStyle(
                      fontSize: 20.0, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(user?.email ?? "", style: detailStyle),
                Text(user?.phoneNo ?? "", style: detailStyle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
