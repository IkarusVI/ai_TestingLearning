import {test, expect} from '@playwright/test';

test("prueba de login", async({page})=>{
    await page.goto("https://account.beanywoodcafe.com/")

    //Get Username
    const usernameField = page.getByPlaceholder("email");

    //Get Next Button
    const goNextButton = page.getByRole('button', {
        name:("Continue"),
        exact:true
    })


    //Fill Data and go to register



    

     await usernameField.fill("soytomas@gmail.com");
     await goNextButton.click();

  


})