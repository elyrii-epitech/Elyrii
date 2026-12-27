Elyrii AI API Reference
=======================

This reference is generated from the Python code in ``elyrii_ai``. The guides about the
architecture, hosting, training and evaluation are in the AI section of the main
documentation site.

What the app uses
-----------------

The app gets its replies from ``kafka_bridge.py``. It reads messages from Kafka and asks a
model served by Ollama. The background workers work the same way: ``quest_worker.py``,
``extraction_worker.py``, ``journal_extraction_worker.py``, ``summary_worker.py`` and
``embedding_worker.py``.

.. note::

   ``elyrii_ai.ai``, ``elyrii_ai.ai_config`` and ``elyrii_ai.controller`` belong to a first
   prototype that ran vLLM on Fly.io. The app does not use them, and they are not
   maintained. :doc:`configuration` and :doc:`deployment` describe this prototype only.

Contents
--------

.. toctree::
   :maxdepth: 2
   :caption: Documentation

   api
   extraction
   configuration
   deployment

Indices and tables
==================

* :ref:`genindex`
* :ref:`modindex`
* :ref:`search`
