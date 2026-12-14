#pragma once
#include <memory>
#include "GameState.h"
#include "Singleton.h"

namespace dae
{
    class GameStateManager final : public Singleton<GameStateManager>
    {
    public:

        void Update();

        // Requests a state change. The switch happens at the start of the next Update(),
        // so it is safe to call from inside input commands or event handlers.
        void ChangeState(std::unique_ptr<GameState> newState);


    private:
        friend class Singleton<GameStateManager>;
        GameStateManager() = default;
        ~GameStateManager() = default;

        void SwitchTo(std::unique_ptr<GameState> newState);

        std::unique_ptr<GameState> m_pCurrentState{ nullptr };
        std::unique_ptr<GameState> m_pPendingState{ nullptr };
    };
}
