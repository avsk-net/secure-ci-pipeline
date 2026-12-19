"""A deliberately unreliable test, kept to demonstrate quarantine. It is registered in app/quarantine.yml.
It must never gate a merge; the `quarantine` job runs it separately and the registry enforces an expiry date."""

import random

import pytest


@pytest.mark.quarantine
def test_flaky_example():
    assert random.random() > 0.3  # fails about 30% of the time
