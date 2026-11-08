import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/mission_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/ui.dart';
import 'mission_detail_screen.dart';

class CreateRequestScreen extends StatefulWidget {
  const CreateRequestScreen({
    super.key,
    required this.serviceId,
    this.technicianId,
    this.technicianName,
    this.suggestedPrice,
  });

  final String serviceId;
  final String? technicianId;
  final String? technicianName;
  final int? suggestedPrice;

  @override
  State<CreateRequestScreen> createState() => _CreateRequestScreenState();
}

class _CreateRequestScreenState extends State<CreateRequestScreen> {
  final _description = TextEditingController();
  final _address = TextEditingController();
  late String _serviceId = widget.serviceId;
  late int _price =
      widget.suggestedPrice ?? serviceById(widget.serviceId).price;
  bool _loading = false;
  XFile? _photo;

  @override
  void initState() {
    super.initState();
    final location = context.read<LocationProvider>();
    _address.text = location.address ?? location.city;
  }

  @override
  void dispose() {
    _description.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final file = await context.read<StorageService>().pickImage();
    if (file != null) setState(() => _photo = file);
  }

  Future<void> _submit() async {
    final user = context.read<AuthProvider>().user;
    final location = context.read<LocationProvider>();
    if (user == null) return;
    setState(() => _loading = true);
    try {
      final missions = context.read<MissionService>();
      final storage = context.read<StorageService>();
      final id = await missions.create(
        clientId: user.id,
        clientName: user.name,
        serviceType: _serviceId,
        description: _description.text,
        address: _address.text,
        city: location.city,
        lat: location.lat,
        lng: location.lng,
        indicativePrice: _price,
        technicianId: widget.technicianId,
      );
      final photo = _photo;
      if (photo != null) {
        final url = await storage.uploadIssuePhoto(id, photo);
        await missions.attachPhoto(id, url);
      }
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => MissionDetailScreen(missionId: id)),
      );
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = serviceById(_serviceId);
    final direct = widget.technicianName != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle demande')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Text(
            direct ? 'Demande à ${widget.technicianName}' : 'Demande ouverte',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            direct
                ? 'Seul ce dépanneur recevra la notification.'
                : 'Les dépanneurs disponibles dans leur zone pourront accepter.',
            style: const TextStyle(color: AppColors.muted, height: 1.35),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _serviceId,
            decoration: const InputDecoration(labelText: 'Métier'),
            items: [
              for (final item in serviceCatalog)
                DropdownMenuItem(value: item.id, child: Text(item.label)),
            ],
            onChanged: (v) => setState(() {
              _serviceId = v ?? _serviceId;
              _price = serviceById(_serviceId).price;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: 'Que se passe-t-il ?',
              hintText: service.blurb,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            decoration: const InputDecoration(
              labelText: 'Adresse ou repère',
              prefixIcon: Icon(Icons.place_outlined),
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _pickPhoto,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(_photo == null ? 'Ajouter une photo' : 'Photo ajoutée'),
          ),
          const SizedBox(height: 8),
          Text('Budget indicatif : ${formatFcfa(_price)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Slider(
            value: _price.clamp(2000, 80000).toDouble(),
            min: 2000,
            max: 80000,
            divisions: 78,
            onChanged: (v) => setState(() => _price = v.round()),
          ),
          const Text(
            'Ce n’est pas un paiement. Le montant est confirmé à l’acceptation, puis réglé en Mobile Money ou en espèces.',
            style: TextStyle(color: AppColors.muted, height: 1.35),
          ),
          const SizedBox(height: 18),
          GdButton(
              label: 'Envoyer la demande',
              loading: _loading,
              onPressed: _submit),
        ],
      ),
    );
  }
}
