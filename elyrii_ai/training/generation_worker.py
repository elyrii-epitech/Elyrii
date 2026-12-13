"""Process ownership guarantees generation CUDA arenas exit before local judging."""
import multiprocessing

from .run_store import EvaluationError, safe_error


def _generate(pipe, args, kwargs):
    try:
        from .generation import generate_run
        generate_run(*args, **kwargs)
        pipe.send({'status': 'completed'})
    except BaseException as exc:
        pipe.send({'status': 'failed', 'error': safe_error(exc), 'interrupted': isinstance(exc, KeyboardInterrupt)})
    finally:
        pipe.close()


def generate_isolated(*args, **kwargs):
    """The child writes the normal journal; no tensor or model crosses the pipe."""
    ctx = multiprocessing.get_context('spawn')
    parent, child = ctx.Pipe()
    process = ctx.Process(target=_generate, args=(child, args, kwargs))
    process.start()
    child.close()
    try:
        while not parent.poll(.5):
            if not process.is_alive():
                raise EvaluationError('Generation worker exited; durable responses retained for resume')
        try:
            result = parent.recv()
        except EOFError:
            raise EvaluationError('Generation worker exited without a result; resume durable generation') from None
        process.join(30)
        if process.is_alive():
            raise EvaluationError('Generation worker did not exit; judge startup blocked')
        if result.get('interrupted'):
            raise KeyboardInterrupt()
        if result['status'] != 'completed' or process.exitcode != 0:
            raise EvaluationError(result.get('error', 'Generation worker failed'))
    finally:
        if process.is_alive():
            process.terminate(); process.join(5)
            if process.is_alive(): process.kill(); process.join(5)
        parent.close()
