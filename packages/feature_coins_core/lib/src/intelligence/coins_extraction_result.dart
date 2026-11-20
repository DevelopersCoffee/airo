import 'package:equatable/equatable.dart';

import 'coins_extraction_failure.dart';

/// The outcome of a typed constrained-extraction call.
///
/// Ensures strict schema containment: an [ExtractionResult] either contains
/// a fully validated, typed struct [data] or a structured [failure].
/// Free text is never leaked as a valid payload.
class ExtractionResult<T> extends Equatable {
  const ExtractionResult.success(T data)
      : data = data,
        failure = null;

  const ExtractionResult.failure(ExtractionFailure failure)
      : data = null,
        failure = failure;

  final T? data;
  final ExtractionFailure? failure;

  bool get isSuccess => data != null;
  bool get isFailure => failure != null;

  R when<R>({
    required R Function(T data) success,
    required R Function(ExtractionFailure failure) failure,
  }) {
    if (isSuccess) {
      return success(data as T);
    }
    return failure(this.failure!);
  }

  @override
  List<Object?> get props => [data, failure];
}
