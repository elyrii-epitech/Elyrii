API Reference
=============

.. module:: elyrii_ai

This section contains the detailed API documentation for all modules in the Elyrii AI package.

AI Module (unused prototype)
----------------------------

Client and settings of the first vLLM prototype. The app does not use them.

.. automodule:: elyrii_ai.ai
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

.. automodule:: elyrii_ai.ai_config
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

Controller (unused prototype)
-----------------------------

FastAPI controller that started the prototype's GPU machine on Fly.io.

.. automodule:: elyrii_ai.controller.controller
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

Training
--------

Data preparation, training and evaluation of the LoRA adapter.

.. automodule:: elyrii_ai.training.prepare_data
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

.. automodule:: elyrii_ai.training.train
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

.. automodule:: elyrii_ai.training.evaluate
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

Chat safety
-----------

Adds an emergency number to a chat reply when the model forgot it.

.. automodule:: elyrii_ai.crisis_safety
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource

Prompt
------

AI system prompt utility functions.

.. automodule:: elyrii_ai.prompt.system_prompt
   :members:
   :undoc-members:
   :show-inheritance:
   :member-order: bysource
