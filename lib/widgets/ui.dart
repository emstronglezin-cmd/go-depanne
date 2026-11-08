import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/catalog.dart';
import '../core/formatters.dart';
import '../core/geo.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../models/mission.dart';
import '../models/technician_profile.dart';

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.danger : AppColors.ink,
    ),
  );
}

class GdButton extends StatelessWidget {
  const GdButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.secondary = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool secondary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final child = loading
        ? const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2.4, color: Colors.white),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
            ],
          );
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(54),
      backgroundColor: danger
          ? AppColors.danger
          : secondary
              ? AppColors.white
              : AppColors.forest,
      foregroundColor: secondary ? AppColors.forest : Colors.white,
      side: secondary ? const BorderSide(color: AppColors.forest) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    );
    return FilledButton(
      onPressed: loading ? null : onPressed,
      style: style,
      child: child,
    );
  }
}

class GdCard extends StatelessWidget {
  const GdCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(16),
      this.onTap});

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    );
  }
}

class AvatarView extends StatelessWidget {
  const AvatarView({super.key, this.url, required this.name, this.radius = 24});

  final String? url;
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.forest,
      child: Text(
        initialsOf(name),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.62,
        ),
      ),
    );
    if (url == null || url!.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: url!,
      imageBuilder: (_, image) => CircleAvatar(
        radius: radius,
        backgroundImage: image,
      ),
      placeholder: (context, url) => fallback,
      errorWidget: (context, url, error) => fallback,
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'pending' => AppColors.goldDeep,
      'accepted' || 'en_route' || 'in_progress' => AppColors.forest,
      'completed' || 'paid' || 'cash' => AppColors.leaf,
      'cancelled' || 'refused' || 'failed' => AppColors.danger,
      _ => AppColors.muted,
    };
    final label = missionStatusLabel(status) == status
        ? paymentStatusLabel(status)
        : missionStatusLabel(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style:
            TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }
}

class RatingStars extends StatelessWidget {
  const RatingStars(
      {super.key, required this.value, this.size = 16, this.onChanged});

  final double value;
  final double size;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = value >= index + 1;
        final half = !filled && value > index;
        final icon = Icon(
          filled
              ? Icons.star_rounded
              : half
                  ? Icons.star_half_rounded
                  : Icons.star_outline_rounded,
          color: AppColors.goldDeep,
          size: size,
        );
        if (onChanged == null) return icon;
        return InkWell(onTap: () => onChanged!(index + 1), child: icon);
      }),
    );
  }
}

class PriceText extends StatelessWidget {
  const PriceText(this.amount, {super.key, this.size = 16});

  final int amount;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      formatFcfa(amount),
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: AppColors.forestDark,
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(
      {super.key,
      required this.title,
      required this.body,
      this.icon = Icons.inbox_outlined});

  final String title;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: AppColors.forest),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.4)),
          ],
        ),
      ),
    );
  }
}

class TechnicianCard extends StatelessWidget {
  const TechnicianCard({
    super.key,
    required this.profile,
    this.distanceKm,
    required this.onTap,
  });

  final TechnicianProfile profile;
  final double? distanceKm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final service = profile.services.isEmpty
        ? serviceCatalog.last
        : serviceById(profile.services.first);
    return GdCard(
      onTap: onTap,
      child: Row(
        children: [
          AvatarView(url: profile.photoUrl, name: profile.name, radius: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        profile.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16),
                      ),
                    ),
                    if (profile.isFeatured)
                      const Icon(Icons.bolt_rounded,
                          color: AppColors.goldDeep, size: 18),
                    if (profile.verified)
                      const Icon(Icons.verified_rounded,
                          color: AppColors.forest, size: 18),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  profile.services
                      .map((id) => serviceById(id).label)
                      .join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    RatingStars(value: profile.rating, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      profile.reviewCount == 0
                          ? 'Nouveau'
                          : profile.rating.toStringAsFixed(1),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      formatDistance(distanceKm),
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              PriceText(profile.indicativePrice, size: 13),
              const SizedBox(height: 4),
              Text(
                'dès',
                style: TextStyle(fontSize: 11, color: service.color),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.service, required this.onTap});

  final ServiceType service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: service.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(service.icon, color: service.color),
              ),
              const Spacer(),
              Text(service.label,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                service.short,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.muted, fontSize: 12, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.asset(
        'assets/brand/logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
      ),
    );
  }
}
