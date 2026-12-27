vLLM Prototype: Deployment
==========================

.. warning::

   This page describes the unused vLLM prototype. To deploy the AI that the app uses, follow
   the hosting guide in the main documentation site. The prototype's controller has no
   authentication: do not expose it.

Run the commands from the repository root.

Local Client
------------

1. Install dependencies:

.. code-block:: bash

   pip install -r elyrii_ai/requirements.txt

2. Set environment variables:

.. code-block:: bash

   export DEPLOYMENT_MODE=local
   export VLLM_BASE_URL=http://localhost:8000/v1
   export AI_MODEL=mistralai/Mistral-7B-Instruct-v0.2

3. Send a message:

.. code-block:: python

   from elyrii_ai.ai import AI
   from elyrii_ai.ai_config import AIConfig

   config = AIConfig.from_env()
   ai = AI(base_url=config.vllm_base_url, model=config.model_name, timeout=config.timeout)
   response = ai.send_message("Hello!")
   completion = ai.generate_completion("Once upon a time")

Fly.io Deployment
-----------------

The project includes the Fly.io configuration of the prototype. ``fly_controller.toml``
still points to ``elyrii_ai/ControllerDockerfile``, which has moved to
``elyrii_ai/controller/ControllerDockerfile``. Correct the path before deploying.

GPU Machine Setup
~~~~~~~~~~~~~~~~~

1. Deploy GPU machine:

.. code-block:: bash

   fly deploy -c fly_gpu.toml

2. Deploy controller:

.. code-block:: bash

   fly deploy -c fly_controller.toml

3. Set secrets:

.. code-block:: bash

   fly secrets set FLY_API_TOKEN=your_token
   fly secrets set HF_TOKEN=your_hf_token

Docker Deployment
-----------------

Build Docker Image
~~~~~~~~~~~~~~~~~~

.. code-block:: bash

   docker build -f elyrii_ai/Dockerfile -t elyrii-ai:latest .

Run Container
~~~~~~~~~~~~~

.. code-block:: bash

   docker run -d \
     --gpus all \
     -p 8000:8000 \
     -e AI_MODEL=mistralai/Mistral-7B-Instruct-v0.2 \
     -e GPU_MEMORY_UTILIZATION=0.85 \
     elyrii-ai:latest

Health Monitoring
-----------------

Check Service Health
~~~~~~~~~~~~~~~~~~~~

.. code-block:: python

   is_healthy = ai.check_health()
   print(f"Service healthy: {is_healthy}")

Get Available Models
~~~~~~~~~~~~~~~~~~~~

.. code-block:: python

   models = ai.get_models()
   print(f"Available models: {models}")
