import {test, expect} from '@playwright/test';


test("ir a home e ir al primer producto", async({page})=>{


    await page.goto("https://beanywoodcafe.com/");

    //Products
    const firstProduct = page
        .locator("a.product-title")
        .filter({hasText:"BEANY PANEL TEE", })
    


    await firstProduct.first().click();


    await page.waitForTimeout(10000);
})