import 'package:flutter/material.dart';

/// Play / open-source license disclosure. Not a purchase or restore surface.
class PlayLicensePlanTile extends StatelessWidget {
  const PlayLicensePlanTile({super.key});

  static const title = 'License';
  static const plan = 'Free / Open Source';
  static const caption = 'Pro features are not included in this build.';

  @override
  Widget build(BuildContext context) {
    return const ListTile(
      leading: Icon(Icons.verified_outlined),
      title: Text(title),
      subtitle: Text('$plan\n$caption'),
      isThreeLine: true,
    );
  }
}
