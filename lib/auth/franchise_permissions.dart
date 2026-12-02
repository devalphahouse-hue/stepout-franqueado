import '/backend/supabase/supabase.dart';

// Server-managed Auth metadata controls presentation. Database policies and
// the payment endpoint separately enforce the financial restriction.
bool get isFranchiseCollaborator =>
    SupaFlow.client.auth.currentUser?.appMetadata['stepout_franchise_access'] ==
    'colaboradora';

Future<List<FranquiasRow>> loadOperationalFranchise(String? id) async {
  if (!isFranchiseCollaborator) {
    return FranquiasTable().queryRows(queryFn: (q) => q.eqOrNull('id', id));
  }
  final result = await SupaFlow.client.rpc('get_my_franchise_access');
  final data = Map<String, dynamic>.from(result as Map);
  if (data['id'] != id) {
    throw StateError('Franquia indisponível para este acesso.');
  }
  return [FranquiasRow(data)];
}
