FROM ghcr.io/nexu-io/od:latest

USER root
RUN npm install -g @anthropic-ai/claude-code

USER open-design
