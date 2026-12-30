/// A generic result type representing either success or failure.
class Result<S, F> {
  final S? success;
  final F? failure;
  final bool isFailure;

  const Result.success(S value)
      : success = value,
        failure = null,
        isFailure = false;

  const Result.failure(F value)
      : success = null,
        failure = value,
        isFailure = true;

  R fold<R>(R Function(F error) onFailure, R Function(S value) onSuccess) {
    if (isFailure) return onFailure(failure as F);
    return onSuccess(success as S);
  }

  S getSuccess() => success!;
  F getFailure() => failure!;
  bool get isSuccess => !isFailure;
}