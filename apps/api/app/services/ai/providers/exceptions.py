class ProviderError(Exception):
    """Base exception for all provider issues."""
    pass

class ProviderTransientError(ProviderError):
    """Temporary errors (Rate Limits, Timeouts) that should be retried."""
    pass

class ProviderRateLimitError(ProviderError):
    """429 / quota exhausted. Retrying within seconds can't succeed, so the router skips the
    provider straight away and benches it for `retry_after` seconds."""
    def __init__(self, message: str, retry_after: float = 60.0):
        super().__init__(message)
        self.retry_after = retry_after

class ProviderAuthenticationError(ProviderError):
    """Authentication failures that should NOT be retried."""
    pass

class ProviderConfigurationError(ProviderError):
    """Configuration failures that should NOT be retried."""
    pass

class AllProvidersFailedError(ProviderError):
    """Raised when the router exhausts its fallback chain completely."""
    pass
