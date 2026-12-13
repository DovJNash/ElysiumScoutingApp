import 'blob_store.dart';
import 'local_db_prefs.dart';
import 'local_db_service.dart';

LocalDbService createLocalDb() => PrefsLocalDb(blobs: BlobStore.instance);
