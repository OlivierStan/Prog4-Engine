#include "GameStateManager.h"

void dae::GameStateManager::Update()
{
    if (m_pPendingState)
    {
        SwitchTo(std::move(m_pPendingState));
    }

    if (m_pCurrentState)
    {
        auto nextState = m_pCurrentState->Update();

        if (nextState != nullptr)
        {
            SwitchTo(std::move(nextState));
        }
    }
}

void dae::GameStateManager::ChangeState(std::unique_ptr<GameState> newState)
{
    m_pPendingState = std::move(newState);
}

void dae::GameStateManager::SwitchTo(std::unique_ptr<GameState> newState)
{
    if (m_pCurrentState)
    {
        m_pCurrentState->OnExit();
    }

    m_pCurrentState = std::move(newState);

    if (m_pCurrentState)
    {
        m_pCurrentState->OnEnter();
    }
}