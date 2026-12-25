import '../reviews/review.dart';
import 'download_epub.dart';
import 'epub_source_snapshot.dart';

class ContinuousReviewPending implements Exception {
  const ContinuousReviewPending(this.reason);
  final String reason;
}
class ContinuousReviewWorkspace {
  static Future<Set<String>> reservedSnapshots() async => const {};
  static Future<bool> discardIdleSnapshot(EpubSnapshotInfo selected) async => false;
  static Never _unsupported()=>throw UnsupportedError('连续任务仅原生端支持');
  static void configureDirectory(String path){}
  static Duration minimumDebitInterval=const Duration(milliseconds:500);
  static Future<void> purgeExpired() async {}
  static Future<ContinuousReviewWorkspace> open(String id) async=>_unsupported();
  static Future<ContinuousReviewWorkspace> create(String id,EpubSourceSnapshot snapshot,{
    List<Review> preservedReviews=const [],PreservedEpubMedia preservedMedia=PreservedEpubMedia.empty,
    String? priorCoverage,Map<String,String> evaluationFields=const {},
  }) async=>_unsupported();
  static Future<void> discard(String id) async=>_unsupported();
  String get id=>_unsupported();
  int get used=>_unsupported();
  int get limit=>_unsupported();
  int get remaining=>_unsupported();
  int get storedRows=>_unsupported();
  bool get allowPartial=>_unsupported();
  bool get bookComplete=>_unsupported();
  bool get paragraphComplete=>_unsupported();
  bool get sourceStopped=>_unsupported();
  bool get paused=>_unsupported();
  String? get coverage=>_unsupported();
  Map<(String,int,String),int> get sourceCounts=>_unsupported();
  String? get outputDigest=>_unsupported();
  Map<String,Object?> get outputMetrics=>_unsupported();
  List<String> get outputWarnings=>_unsupported();
  Map<String,String> get evaluation=>_unsupported();
  Future<EpubSnapshotReader> reader() async=>_unsupported();
  Future<PreservedEpubMedia> preservedMedia() async=>_unsupported();
  Future<EpubSourceSnapshot> snapshot() async=>_unsupported();
  Future<void> reserve() async=>_unsupported();
  Future<void> startSession() async=>_unsupported();
  Future<void> closeSession() async=>_unsupported();
  Future<List<Review>> rows() async=>_unsupported();
  Future<List<Review>> preservedRows() async=>_unsupported();
  Future<void> persist(List<Review> rows) async=>_unsupported();
  Future<void> saveReport(DownloadReviewData data,Map<String,Object?> metrics,{required bool bookDone,required bool stopped}) async=>_unsupported();
  Future<DownloadReviewData> data() async=>_unsupported();
  Future<void> recordOutput(String digest,Map<String,Object?> metrics,List<String> warnings) async=>_unsupported();
}
